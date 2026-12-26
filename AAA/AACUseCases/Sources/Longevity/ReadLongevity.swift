import AAJServices
import AANModels
import AARFoundation
import Dependencies
import Foundation

/// Each section can be refreshed independently without touching Today, its anchors or its launch preview.
public struct ReadLongevity: Sendable {
  enum LoadError: Error { case invalidCalendar }

  public enum Section: CaseIterable, Sendable {
    case fitness, sleep, restingHeartRate, heartPoints
  }

  public enum Access: Sendable {
    case profile, effort
  }

  public enum Age: Sendable, Equatable {
    case needsAuthorization, profileMissing, outsideRange, insufficient, failed
    case estimate(FitnessAge, actual: Int)
  }

  public struct Average: Sendable, Equatable {
    public let value: Double
    public let days: Int
  }

  /// Longest first, both for selection and for the minimums shown in the calculation notes.
  public enum Period: CaseIterable, Sendable {
    case threeMonths, thirtyDays, sevenDays

    public var dayCount: Int? {
      switch self {
      case .threeMonths: nil
      case .thirtyDays: 30
      case .sevenDays: 7
      }
    }
  }

  /// Product thresholds per side. Consecutive-night shifts and intermittent VO₂ Max readings
  /// are less frequent than daily readings. A single fitness reading never determines a trend.
  public struct Coverage: Sendable {
    public static let daily = Self(threeMonths: 45, thirtyDays: 15, sevenDays: 4)
    public static let sleepRegularity = Self(threeMonths: 30, thirtyDays: 10, sevenDays: 3)
    public static let cardioFitness = Self(threeMonths: 3, thirtyDays: 2, sevenDays: 2)

    private let threeMonths: Int
    private let thirtyDays: Int
    private let sevenDays: Int

    public func minimumDays(for period: Period) -> Int {
      switch period {
      case .threeMonths: threeMonths
      case .thirtyDays: thirtyDays
      case .sevenDays: sevenDays
      }
    }
  }

  public enum Trend: Sendable, Equatable {
    case needsAuthorization, failed
    case comparison(period: Period, recent: Average, previous: Average)
    /// No period qualifies. Preserve the available three-month averages without interpreting a change.
    case summary(recent: Average?, previous: Average?)
  }

  public enum Update: Sendable {
    case fitness(Trend, age: Age, source: URL?)
    case sleep(Trend, regularity: Trend)
    case restingHeartRate(Trend)
    case heartPoints(Trend)
  }

  public typealias Preview = @MainActor @Sendable (Update?) -> Void

  @Dependency(\.healthAuthorizationRepository) private var authorization
  private let repository = LongevityRepository()

  public init() {}

  /// Called only after the corresponding user action on the Longevity tab.
  public func request(_ access: Access) async throws {
    try await authorization.requestReadAuthorization(for: access == .profile ? .longevityProfile : .physicalEffort)
  }

  public func observeEffort(_ receive: @MainActor @Sendable () -> Void) async {
    do {
      guard try await !authorization.needsAuthorizationRequest(for: .physicalEffort) else {
        return
      }
      try await repository.observePhysicalEffort {
        await receive()
      }
    } catch {
      if !Task.isCancelled {
        Self.log(error, operation: "observe effort")
      }
    }
  }

  @concurrent public func callAsFunction(
    _ section: Section, context: HealthDateContext, onPreview: Preview? = nil
  ) async throws -> Update {
    try Task.checkCancellation()
    guard let window = LongevityWindow(now: context.now, calendar: context.calendar) else {
      throw LoadError.invalidCalendar
    }
    switch section {
    case .fitness:
      return try await fitness(in: window, onPreview: onPreview)
    case .sleep:
      if let onPreview {
        let cached = try await repository.cachedSleep(in: window.interval, calendar: window.calendar)
        await onPreview(cached.map { sleepUpdate($0, in: window) })
      }
      let daily = try await repository.synchronizeSleep(
        in: window.interval, calendar: window.calendar, project: window.sleepDays
      )
      return sleepUpdate(daily, in: window)
    case .restingHeartRate:
      if let onPreview {
        let cached = try await repository.cachedDaily(
          for: .restingHeartRate, in: window.interval, calendar: window.calendar
        )
        await onPreview(cached.map { .restingHeartRate(window.trend($0, coverage: .daily)) })
      }
      let daily = try await repository.synchronizeMeasurements(
        for: .restingHeartRate, in: window.interval, calendar: window.calendar, project: window.daily
      )
      return .restingHeartRate(window.trend(daily, coverage: .daily))
    case .heartPoints:
      if try await authorization.needsAuthorizationRequest(for: .physicalEffort) {
        return .heartPoints(.needsAuthorization)
      }
      if let onPreview {
        let cached = try await repository.cachedDaily(for: .heartPoints, in: window.interval, calendar: window.calendar)
        await onPreview(cached.map { .heartPoints(window.trend($0, coverage: .daily)) })
      }
      let daily = try await repository.synchronizeHeartPoints(in: window.interval, calendar: window.calendar) {
        try HeartPoints.daily(from: $0, in: window.interval, calendar: window.calendar)
      }
      return .heartPoints(window.trend(daily, coverage: .daily))
    }
  }

  private func sleepUpdate(_ daily: [Date: LongevitySleepDay], in window: LongevityWindow) -> Update {
    let trends = window.sleep(daily)
    return .sleep(trends.duration, regularity: trends.regularity)
  }

  private func fitness(in window: LongevityWindow, onPreview: Preview?) async throws -> Update {
    let source = FitnessAge.source
    do {
      var preview: (daily: [Date: Double], age: Age)?
      if let onPreview {
        if let cached = try await repository.cachedDaily(for: .vo2Max, in: window.interval, calendar: window.calendar) {
          // Profile access can change independently of VO₂ Max. Only reuse age within this read.
          let age = try await age(for: cached, in: window)
          preview = (cached, age)
          await onPreview(.fitness(window.trend(cached, coverage: .cardioFitness), age: age, source: source))
        } else {
          await onPreview(nil)
        }
      }
      let daily = try await repository.synchronizeMeasurements(
        for: .vo2Max, in: window.interval, calendar: window.calendar, project: window.daily
      )
      let result = if let preview, preview.daily == daily {
        preview.age
      } else {
        try await age(for: daily, in: window)
      }
      return .fitness(window.trend(daily, coverage: .cardioFitness), age: result, source: source)
    } catch {
      try Task.checkCancellation()
      Self.log(error, operation: "read cardio fitness")
      return .fitness(.failed, age: .failed, source: source)
    }
  }

  private func age(for daily: [Date: Double], in window: LongevityWindow) async throws -> Age {
    // Keep the optional profile private until there are enough distinct days for an estimate.
    guard daily.count >= FitnessAge.minimumDays else {
      return .insufficient
    }
    do {
      guard try await !authorization.needsAuthorizationRequest(for: .longevityProfile) else {
        return .needsAuthorization
      }
      let months = try await repository.ageInMonths(asOf: window.interval.end, timeZone: window.calendar.timeZone)
      let sex = try await repository.referenceSex()
      return LongevityWindow.fitnessAge(daily: daily, months: months, sex: sex)
    } catch {
      try Task.checkCancellation()
      Self.log(error, operation: "profile")
      return .failed
    }
  }

  private static func log(_ error: any Error, operation: String) {
    AppLogging.logger(category: "Longevity")
      .error("Unable to \(operation), code \((error as NSError).code).")
  }
}
