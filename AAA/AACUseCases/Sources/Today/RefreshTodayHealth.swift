import AAKHealthKit
import AANModels
import Dependencies
import Foundation
import OSLog

public struct RefreshTodayHealth: Sendable {
  public enum Request: Sendable, Equatable {
    case automatic
    case refresh
    case connect(AppleHealthReadScope)

    fileprivate var authorization: AppleHealthReadScope? {
      guard case let .connect(scope) = self else {
        return nil
      }
      return scope
    }
  }

  public enum Update: Sendable {
    case needsAuthorization
    case unavailable
    case restricted
    case failed
    case readingMeasurements
    case sleepNeedsAuthorization
    case sleep(SleepSummary?)
    case sleepFailed
    case measurement(TodayHealthMetric, Reading)
  }

  public enum Reading: Sendable {
    case empty
    case heartRate(HeartRateSummary)
    case bloodOxygen(BloodOxygenSample)
    case respiratoryRate(RespiratoryRateSample)
    case restingHeartRate(RestingHeartRateSample?, assessment: TodayBaselineAssessment)
    case heartRateVariability(HeartRateVariabilitySample?, assessment: TodayBaselineAssessment)
    case failed
  }

  private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "BeatSense", category: "Today")
  @Dependency(\.appleHealthClient) private var appleHealth
  private let prepareRead = PrepareHealthRead()
  private let readTodaySleep = ReadTodaySleep()

  public init() {}

  /// Each selected chart interval uses the samples currently visible in HealthKit.
  @concurrent public func readTimeline(
    for metric: TodayHealthMetric,
    in interval: DateInterval
  ) async throws -> [IntradayHealthPoint] {
    let end = min(interval.end, .now)
    guard interval.start < end else {
      return []
    }
    let samples = try await appleHealth.measurements(for: metric, in: DateInterval(start: interval.start, end: end))
    try Task.checkCancellation()
    var timeline = IntradayHealthTimeline(interval: interval)
    for sample in samples {
      timeline.add(sample)
    }
    return timeline.points
  }

  /// Deliver incremental updates and check the caller's refresh identity on the same actor.
  @MainActor public func callAsFunction(
    _ request: Request = .automatic,
    isCurrent: @MainActor () -> Bool,
    onUpdate: @MainActor (Update) -> Void
  ) async {
    guard !Task.isCancelled, isCurrent() else {
      return
    }
    let scope = request.authorization
    let historyAuthorization = scope == .sleep ? nil : scope
    let status = await prepareRead(requesting: historyAuthorization)
    guard !Task.isCancelled, isCurrent() else {
      return
    }
    if let update = authorizationUpdate(for: status) {
      onUpdate(update)
      return
    }
    guard status == .ready else {
      return
    }

    guard let projection = ReadTodayHealth(now: .now, calendar: .current) else {
      onUpdate(.failed)
      return
    }
    onUpdate(.readingMeasurements)
    async let sleep: Void = refreshSleep(for: request, isCurrent: isCurrent, onUpdate: onUpdate)
    await withTaskGroup(of: Update.self) { group in
      for metric in TodayHealthMetric.allCases {
        group.addTask { await measurementUpdate(for: metric, using: projection) }
      }
      for await update in group {
        guard !Task.isCancelled, isCurrent() else {
          group.cancelAll()
          return
        }
        onUpdate(update)
      }
    }
    await sleep
  }

  @concurrent private func measurementUpdate(
    for metric: TodayHealthMetric,
    using projection: ReadTodayHealth
  ) async -> Update {
    do {
      let samples = try await appleHealth.measurements(for: metric, in: projection.queryInterval(for: metric))
      try Task.checkCancellation()
      return .measurement(metric, projection(metric, from: samples).reading)
    } catch {
      if !Task.isCancelled {
        let code = (error as NSError).code
        Self.logger
          .error("Metric read failed for \(metric.rawValue, privacy: .public), code \(code, privacy: .public).")
      }
      return .measurement(metric, .failed)
    }
  }

  @MainActor private func refreshSleep(
    for request: Request,
    isCurrent: @MainActor () -> Bool,
    onUpdate: @MainActor (Update) -> Void
  ) async {
    let update: Update
    do {
      let summary = try await readTodaySleep(requestAuthorization: request == .connect(.sleep))
      update = .sleep(summary)
    } catch ReadTodaySleep.ReadError.needsAuthorization {
      update = .sleepNeedsAuthorization
    } catch is CancellationError where request == .connect(.sleep) {
      update = .sleepNeedsAuthorization
    } catch {
      update = .sleepFailed
    }
    guard !Task.isCancelled, isCurrent() else {
      return
    }
    onUpdate(update)
  }

  private func authorizationUpdate(for status: PrepareHealthRead.Status) -> Update? {
    switch status {
    case .ready, .cancelled: nil
    case .needsAuthorization: .needsAuthorization
    case .unavailable: .unavailable
    case .restricted: .restricted
    case .failed: .failed
    }
  }
}
