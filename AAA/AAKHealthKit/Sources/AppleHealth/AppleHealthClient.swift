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
  /// Completed calendar months, or nil when no usable birth date is visible.
  func ageInMonths(asOf date: Date, timeZone: TimeZone) async throws -> Int? {
    try await source.ageInMonths(asOf: date, timeZone: timeZone)
  }

  /// Only an explicitly available cohort in the reference tables is usable.
  func referenceSex() async throws -> FitnessReferenceSex? {
    try await source.referenceSex()
  }

  /// Returns the latest visible heart rate, or nil when no measurement is visible.
  func latestHeartRate() async throws -> HeartRateSample? {
    try await source.latestHeartRate()
  }

  /// Whether the system would show the read authorization sheet for these types.
  func needsAuthorizationRequest(for scope: AppleHealthReadScope) async throws -> Bool {
    try await source.needsAuthorizationRequest(for: scope)
  }

  /// False means no access could be confirmed, including a fully authorized but empty store.
  func hasReadAccess() async throws -> Bool {
    try await source.hasReadAccess()
  }

  /// Completion signals that the system finished the request. Read access remains private.
  func requestReadAuthorization(for scope: AppleHealthReadScope) async throws {
    try await source.requestReadAuthorization(for: scope)
  }

  /// Observes sample changes for the lifetime of `consume`. Cancellation stops observation.
  func observeSampleChanges(_ consume: @Sendable (Set<HealthChange>) async -> Void) async throws {
    try await source.observeSampleChanges(consume)
  }

  /// Optional effort updates never trigger a Today or Trends sync.
  func observePhysicalEffort(_ consume: @Sendable () async -> Void) async throws {
    try await source.observePhysicalEffort(consume)
  }

  /// Require visible effort and a resumable read boundary before showing cached daily points.
  func canPreviewPhysicalEffort(in interval: DateInterval, since cursor: HealthMeasurementCursor) async throws -> Bool {
    try await source.canPreviewPhysicalEffort(in: interval, since: cursor)
  }

  /// Reconcile complete local days so overlapping intensities are counted only once.
  func physicalEffortChanges(
    in interval: DateInterval, calendar: Calendar, since cursor: HealthMeasurementCursor?
  ) async throws -> PhysicalEffortChanges {
    try await source.physicalEffortChanges(in: interval, calendar: calendar, since: cursor)
  }

  func canPreviewLongevityMeasurements(
    for metric: TodayHealthMetric, in interval: DateInterval, since cursor: HealthMeasurementCursor
  ) async throws -> Bool {
    try await source.canPreviewLongevityMeasurements(for: metric, in: interval, since: cursor)
  }

  func canPreviewLongevitySleep(
    in interval: DateInterval, calendar: Calendar, since cursor: SleepHistoryCursor
  ) async throws -> Bool {
    try await source.canPreviewLongevitySleep(in: interval, calendar: calendar, since: cursor)
  }

  /// Only resting heart rate and cardio fitness use daily last readings on the Longevity tab.
  func longevityMeasurementChanges(
    for metric: TodayHealthMetric, in interval: DateInterval, calendar: Calendar, since cursor: HealthMeasurementCursor?
  ) async throws -> LongevityMeasurementChanges {
    try await source.longevityMeasurementChanges(for: metric, in: interval, calendar: calendar, since: cursor)
  }

  /// Merge requested wake days with the anchored delta before resolving main sleeps.
  func sleepChanges(
    in history: DateInterval, calendar: Calendar, since cursor: SleepHistoryCursor?, refreshWakeDays: Set<Date> = []
  ) async throws -> SleepHistoryChanges {
    try await source.sleepChanges(in: history, calendar: calendar, since: cursor, refreshWakeDays: refreshWakeDays)
  }

  /// Returns visible sleep and wake intervals with their original endpoints.
  func sleepSamples(in interval: DateInterval) async throws -> [SleepSample] {
    try await source.sleepSamples(in: interval)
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
    // The backfill worker inherits the foreground task that first scheduled it.
    try await HealthKitRequest.$reasonForRead.withValue(.backfill) {
      try await source.olderMeasurements(for: metric, before: cutoff, since: cursor, allowRestart: allowRestart)
    }
  }

  func olderSleep(
    before cutoff: Date, calendar: Calendar, since cursor: SleepHistoryCursor?, allowRestart: Bool
  ) async throws -> (changes: SleepHistoryChanges, hasMore: Bool)? {
    try await HealthKitRequest.$reasonForRead.withValue(.backfill) {
      try await source.olderSleep(before: cutoff, calendar: calendar, since: cursor, allowRestart: allowRestart)
    }
  }
}
