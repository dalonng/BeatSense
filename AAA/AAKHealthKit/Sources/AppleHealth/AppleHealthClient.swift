import AANModels
import Dependencies
import Foundation

public struct AppleHealthClient: Sendable {
  private let source = HealthKitDataSource()

  /// Copies of the client share the same HealthKit store and authorization requests.
  public init() {}
}

private enum AppleHealthClientKey: DependencyKey {
  static let liveValue = AppleHealthClient()
}

public extension DependencyValues {
  var appleHealthClient: AppleHealthClient {
    get { self[AppleHealthClientKey.self] }
    set { self[AppleHealthClientKey.self] = newValue }
  }
}

public extension AppleHealthClient {
  /// Returns the latest visible heart rate, or nil when no measurement is visible.
  func latestHeartRate() async throws -> HeartRateSample? {
    try await source.latestHeartRate()
  }

  /// Whether the system would show the read authorization sheet for these types.
  func needsAuthorizationRequest(for scope: AppleHealthReadScope) async throws -> Bool {
    try await source.needsAuthorizationRequest(for: scope)
  }

  /// Completion signals that the system finished the request. Read access remains private.
  func requestReadAuthorization(for scope: AppleHealthReadScope) async throws {
    try await source.requestReadAuthorization(for: scope)
  }

  /// Observes sample changes for the lifetime of `consume`. Cancellation stops observation.
  func observeSampleChanges(_ consume: @Sendable (Set<HealthChange>) async -> Void) async throws {
    try await source.observeSampleChanges(consume)
  }

  /// Initial wake-day summaries and subsequent corrections share an independent sleep anchor.
  func sleepChanges(
    in history: DateInterval, calendar: Calendar, since cursor: SleepHistoryCursor?
  ) async throws -> SleepHistoryChanges {
    try await source.sleepChanges(in: history, calendar: calendar, since: cursor)
  }

  /// Returns visible sleep and wake intervals with their original endpoints.
  func sleepSamples(in interval: DateInterval) async throws -> [SleepSample] {
    try await source.sleepSamples(in: interval)
  }

  /// Returns one visible main sleep per local wake day, from the day containing `firstWakeDay`
  /// through `now`, in chronological order. Days without visible sleep are omitted.
  func sleepSessions(wakingSince firstWakeDay: Date, now: Date, calendar: Calendar) async throws -> [SleepSession] {
    try Task.checkCancellation()
    guard firstWakeDay.timeIntervalSinceReferenceDate.isFinite, now.timeIntervalSinceReferenceDate.isFinite else {
      throw AppleHealthError.queryFailed
    }
    let firstDayStart = calendar.startOfDay(for: firstWakeDay)
    guard firstDayStart <= now else {
      throw AppleHealthError.queryFailed
    }
    // Include the preceding local night so the first wake day's main sleep can cross midnight.
    let previousDayStart = calendar.startOfDay(for: firstDayStart.addingTimeInterval(-1))
    let interval = DateInterval(start: previousDayStart, end: now)
    let samples = try await sleepSamples(in: interval)
    try Task.checkCancellation()
    return MainSleepSession.sessions(from: samples, in: interval, wakingSince: firstDayStart, calendar: calendar)
  }

  /// Visible readings ending in [start, end), newest first, with condensed samples expanded.
  func measurements(for metric: TodayHealthMetric, in interval: DateInterval) async throws -> [HealthMeasurement] {
    try await source.measurements(for: metric, in: interval)
  }

  /// Read one page. Persist the returned cursor before requesting the next page.
  func measurementChanges(
    for metric: TodayHealthMetric, in interval: DateInterval, since cursor: HealthMeasurementCursor?
  ) async throws -> HealthMeasurementChanges {
    try await source.measurementChanges(for: metric, in: interval, since: cursor)
  }

  /// Read a bounded page outside the foreground projection, using a separate anchor per type.
  func olderMeasurements(
    for metric: TodayHealthMetric, before cutoff: Date, since cursor: HealthMeasurementCursor?, allowRestart: Bool
  ) async throws -> HealthMeasurementChanges? {
    try await source.olderMeasurements(for: metric, before: cutoff, since: cursor, allowRestart: allowRestart)
  }

  func olderSleep(
    before cutoff: Date, calendar: Calendar, since cursor: SleepHistoryCursor?, allowRestart: Bool
  ) async throws -> (changes: SleepHistoryChanges, hasMore: Bool)? {
    try await source.olderSleep(before: cutoff, calendar: calendar, since: cursor, allowRestart: allowRestart)
  }
}
