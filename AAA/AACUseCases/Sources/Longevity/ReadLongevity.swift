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

  public enum Trend: Sendable, Equatable {
    case needsAuthorization, failed
    case comparison(recent: Average?, previous: Average?)
  }

  public enum Update: Sendable {
    case fitness(Trend, age: Age, source: URL?)
    case sleep(Trend, regularity: Trend)
    case restingHeartRate(Trend)
    case heartPoints(Trend)
  }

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

  @concurrent public func callAsFunction(_ section: Section) async throws -> Update {
    try Task.checkCancellation()
    guard let window = LongevityWindow(now: .now, calendar: .current) else {
      throw LoadError.invalidCalendar
    }
    switch section {
    case .fitness:
      return try await fitness(in: window)
    case .sleep:
      let nights = try await repository.mainSleeps(in: window.interval, calendar: window.calendar)
      let trends = window.sleep(nights)
      return .sleep(trends.duration, regularity: trends.regularity)
    case .restingHeartRate:
      let samples = try await repository.measurements(for: .restingHeartRate, in: window.interval)
      return .restingHeartRate(window.trend(window.daily(.restingHeartRate, from: samples)))
    case .heartPoints:
      if try await authorization.needsAuthorizationRequest(for: .physicalEffort) {
        return .heartPoints(.needsAuthorization)
      }
      let samples = try await repository.physicalEffort(in: window.interval)
      let daily = try HeartPoints.daily(from: samples, in: window.interval, calendar: window.calendar)
      return .heartPoints(window.trend(daily))
    }
  }

  private func fitness(in window: LongevityWindow) async throws -> Update {
    let source = FitnessAge.source
    do {
      let samples = try await repository.measurements(for: .vo2Max, in: window.interval)
      let daily = window.daily(.vo2Max, from: samples)
      let trend = window.trend(daily)
      // Keep the optional profile private until there are enough distinct days for an estimate.
      guard daily.count >= FitnessAge.minimumDays else {
        return .fitness(trend, age: .insufficient, source: source)
      }
      let age = try await age(for: daily, in: window)
      return .fitness(trend, age: age, source: source)
    } catch {
      try Task.checkCancellation()
      Self.log(error, operation: "read cardio fitness")
      return .fitness(.failed, age: .failed, source: source)
    }
  }

  private func age(for daily: [Date: Double], in window: LongevityWindow) async throws -> Age {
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
