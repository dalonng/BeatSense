import AAJServices
import AANModels
import Dependencies
import Foundation
import OSLog

public struct RefreshHealthHistory: Sendable {
  public enum Request: Sendable, Equatable {
    case automatic
    case refresh
    case connect(HealthReadScope)

    /// Sleep-only requests belong to ReadTodaySleep. The measurement pass only checks status in that case.
    var measurementAuthorization: HealthReadScope? {
      guard case let .connect(scope) = self, scope != .sleep else {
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
    case synchronized(Set<TodayHealthMetric>)
    case sleepNeedsAuthorization
    case sleep(SleepSession?)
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

  private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "BeatSense", category: "HealthHistory")
  @Dependency(\.healthMeasurementRepository) private var repository
  private let prepareRead = PrepareHealthRead()
  private let readTodaySleep = ReadTodaySleep()

  public init() {}

  /// Use only the measurements saved by a successful foreground sync.
  @concurrent public func readTimeline(
    for metric: TodayHealthMetric,
    in interval: DateInterval
  ) async throws -> [IntradayHealthPoint] {
    let end = min(interval.end, .now)
    guard interval.start < end else {
      return []
    }
    let samples = try await repository.measurements(for: metric, in: DateInterval(start: interval.start, end: end))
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
    let status = await prepareRead(requesting: request.measurementAuthorization)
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

    let now = Date.now
    let calendar = Calendar.current
    guard let projection = ReadTodayHealth(now: now, calendar: calendar),
          let history = ReadDailyHealthTrend(now: now, calendar: calendar)
    else {
      onUpdate(.failed)
      return
    }
    onUpdate(.readingMeasurements)
    async let sleep: Void = refreshSleep(for: request, isCurrent: isCurrent, onUpdate: onUpdate)
    await withTaskGroup(of: MetricResult.self) { group in
      var synchronized: Set<TodayHealthMetric> = []
      for metric in TodayHealthMetric.allCases {
        group.addTask { await measurementUpdate(for: metric, using: projection, history: history) }
      }
      for await result in group {
        guard !Task.isCancelled, isCurrent() else {
          group.cancelAll()
          return
        }
        if result.saved {
          synchronized.insert(result.metric)
        }
        onUpdate(.measurement(result.metric, result.reading))
      }
      if !Task.isCancelled, isCurrent() {
        onUpdate(.synchronized(synchronized))
      }
    }
    await sleep
  }

  private struct MetricResult: Sendable {
    let metric: TodayHealthMetric
    let reading: Reading
    let saved: Bool
  }

  @concurrent private func measurementUpdate(
    for metric: TodayHealthMetric,
    using projection: ReadTodayHealth,
    history: ReadDailyHealthTrend
  ) async -> MetricResult {
    var saved = false
    do {
      try await repository.synchronize(metric, in: history.queryInterval, calendar: history.calendar) { samples in
        history(metric, from: samples)
      }
      // A failure reading Today's raw samples must not hide a successfully committed trend.
      saved = true
      let samples = try await repository.measurements(for: metric, in: projection.queryInterval(for: metric))
      try Task.checkCancellation()
      return MetricResult(metric: metric, reading: projection(metric, from: samples).reading, saved: true)
    } catch {
      if !Task.isCancelled {
        let code = (error as NSError).code
        Self.logger
          .error("Metric read failed for \(metric.rawValue, privacy: .public), code \(code, privacy: .public).")
      }
      return MetricResult(metric: metric, reading: .failed, saved: saved)
    }
  }

  @MainActor private func refreshSleep(
    for request: Request,
    isCurrent: @MainActor () -> Bool,
    onUpdate: @MainActor (Update) -> Void
  ) async {
    let update: Update
    do {
      let session = try await readTodaySleep(requestAuthorization: request == .connect(.sleep))
      update = .sleep(session)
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
