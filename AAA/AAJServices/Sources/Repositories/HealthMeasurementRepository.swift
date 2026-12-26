import AAKHealthKit
import AAMStorages
import AANModels
import AARFoundation
import Dependencies
import Foundation

/// Shares overlapping imports for the same metric. Different metrics can sync independently.
public actor HealthMeasurementRepository {
  public typealias ImportTrace = MeasurementSyncTrace

  public struct SyncTiming: Sendable, Equatable {
    public let acquire: Duration
    public let cursor: Duration
    public let healthKit: Duration
    public let commit: Duration
    public let pages: Int
    public let didChange: Bool
    /// An empty delta can follow a commit in a different scene. Reuse only readings from this revision.
    public let revision: UUID
  }

  private struct Projection: Sendable {
    let history: DateInterval
    let window: DateInterval
    let timeZone: TimeZone
    let sleepRevision: UUID?
    let start: Date
    let requiresNewestFirst: Bool

    init(
      history: DateInterval,
      window: DateInterval,
      timeZone: TimeZone,
      sleep: SleepSummaryRepository.RecentSleep?,
      requiresNewestFirst: Bool
    ) {
      self.history = history
      self.window = window
      self.timeZone = timeZone
      self.requiresNewestFirst = requiresNewestFirst
      sleepRevision = sleep?.revision
      // The earliest HRV point may include the evening before its wake day.
      start = min(window.start, sleep?.asleepByWakeDay[window.start]?.first?.start ?? window.start)
    }
  }

  private struct VerifiedMeasurement {
    let projection: Projection
    let revision: UUID
  }

  @Dependency(\.appleHealthClient) private var appleHealth
  private let store: HealthMeasurementStore
  private let sync = HealthSyncQueue<SyncTiming>()
  private var verified: [TodayHealthMetric: VerifiedMeasurement] = [:]

  public init(store: HealthMeasurementStore = .shared) {
    self.store = store
  }

  /// A second scene may have replaced the heart rate window since this scene last synchronized.
  public var heartRateRevision: UUID? {
    verified[.heartRate]?.revision
  }

  /// Diagnostics cover all local history without exposing readings outside the verified chart window.
  public func storageSummaries() async throws -> [MeasurementStorageSummary] {
    try await store.storageSummaries()
  }

  /// Only the import owner advances the cursor and commits the derived trend.
  @discardableResult
  public func synchronize(
    _ metric: TodayHealthMetric,
    in interval: DateInterval,
    calendar: Calendar,
    sleep: SleepSummaryRepository.RecentSleep? = nil,
    requiresNewestFirst: Bool = true,
    trace: ImportTrace? = nil,
    project: @escaping @Sendable ([HealthMeasurement]) -> HealthTrend
  ) async throws -> SyncTiming {
    try Task.checkCancellation()
    guard interval.hasFiniteBounds, interval.duration > 0,
          let history = HealthHistory.interval(through: interval.end, calendar: calendar),
          interval.start >= history.start
    else {
      throw AppleHealthError.queryFailed
    }
    let projection = Projection(
      history: history,
      window: interval,
      timeZone: calendar.timeZone,
      sleep: sleep,
      requiresNewestFirst: requiresNewestFirst
    )
    let acquireStart = ContinuousClock.now
    return try await sync.run(
      .measurement(metric),
      at: interval.end,
      calendar: calendar,
      sleepRevision: projection.sleepRevision
    ) {
      let acquireDuration = acquireStart.duration(to: .now)
      let timing = try await self.importMeasurements(
        metric, projection: projection, trace: trace, project: project
      )
      return SyncTiming(
        acquire: acquireDuration, cursor: timing.cursor, healthKit: timing.healthKit, commit: timing.commit,
        pages: timing.pages, didChange: timing.didChange, revision: timing.revision
      )
    }
  }

  private func importMeasurements(
    _ metric: TodayHealthMetric, projection: Projection,
    trace: ImportTrace?,
    project: @Sendable ([HealthMeasurement]) -> HealthTrend
  ) async throws -> SyncTiming {
    let timing = try await syncPages(
      metric, projection: projection, trace: trace, project: project
    )
    verified[metric] = VerifiedMeasurement(projection: projection, revision: timing.revision)
    await scheduleBackfill(for: metric, before: projection.history.start, timeZone: projection.timeZone)
    return timing
  }

  /// Recompute respiratory means and adaptive baselines on the first verified sync after launch.
  /// The saved cursor doesn't identify which projection rules produced the local trend.
  private func canReuseProjection(for metric: TodayHealthMetric, sleepRevision: UUID?) -> Bool {
    switch metric {
    case .heartRateVariability: verified[metric] != nil && verified[metric]?.projection.sleepRevision == sleepRevision
    case .respiratoryRate, .restingHeartRate, .vo2Max: verified[metric] != nil
    case .heartRate, .bloodOxygen: true
    }
  }

  private func syncPages(
    _ metric: TodayHealthMetric,
    projection: Projection,
    trace: ImportTrace?,
    project: @Sendable ([HealthMeasurement]) -> HealthTrend
  ) async throws -> SyncTiming {
    try Task.checkCancellation()
    let cursorStart = ContinuousClock.now
    var cursor = try await store.resumeCursor(for: metric)
    let cursorDuration = cursorStart.duration(to: .now)
    let allowProjectionReuse = canReuseProjection(for: metric, sleepRevision: projection.sleepRevision)
    // Most charts project only the last 30 days of the 90-day history. A V4/V5 30-day
    // cursor cannot cover the earlier start, so HealthKit rebuilds that metric once.
    let history = projection.history
    var healthKitDuration: Duration = .zero
    var commitDuration: Duration = .zero
    var pages = 0
    var didChange = false
    while true {
      try Task.checkCancellation()
      let hkStart = ContinuousClock.now
      let changes = try await appleHealth.measurementChanges(for: metric, in: history, since: cursor)
      healthKitDuration += hkStart.duration(to: .now)
      pages += 1
      try Task.checkCancellation()
      if changes.hasMore {
        cursor = try Self.nextCursor(for: changes, after: cursor, page: pages)
      }
      let commitStart = ContinuousClock.now
      let pageChanged = try await store.apply(
        changes,
        for: metric,
        in: history,
        timeZone: projection.timeZone,
        projectingFrom: projection.start,
        allowProjectionReuse: allowProjectionReuse,
        requiresNewestFirst: projection.requiresNewestFirst,
        trace: trace,
        project: project
      )
      didChange = didChange || pageChanged
      commitDuration += commitStart.duration(to: .now)
      if !changes.hasMore {
        return SyncTiming(
          acquire: .zero,
          cursor: cursorDuration,
          healthKit: healthKitDuration,
          commit: commitDuration,
          pages: pages,
          didChange: didChange,
          revision: didChange ? UUID() : (verified[metric]?.revision ?? UUID())
        )
      }
    }
  }

  private static func nextCursor(
    for changes: HealthMeasurementChanges,
    after previous: HealthMeasurementCursor?,
    page: Int
  ) throws -> HealthMeasurementCursor {
    guard let next = changes.cursor, next.anchor != previous?.anchor else {
      throw AppleHealthError.queryFailed
    }
    // A rejected anchor may restart once per refresh, never indefinitely in the paging loop.
    if case .fullWindow = changes.scope, page > 1 {
      throw AppleHealthError.queryFailed
    }
    return next
  }

  private func scheduleBackfill(for metric: TodayHealthMetric, before cutoff: Date, timeZone: TimeZone) async {
    await HealthHistoryBackfill.shared.schedule(.init(type: .measurement(metric)) { [appleHealth, store] allowRestart in
      let previous = try await store.cursor(for: metric, scope: .older)
      guard let page = try await appleHealth.olderMeasurements(
        for: metric,
        before: cutoff,
        since: previous,
        allowRestart: allowRestart
      ) else {
        return false
      }
      try Task.checkCancellation()
      try await store.applyOlderPage(page, for: metric, before: cutoff, timeZone: timeZone)
      return page.hasMore
    })
  }

  /// A window with confirmed access may preview daily aggregates. This never verifies detail reads.
  public func previewTrends(
    in interval: DateInterval, calendar: Calendar
  ) async throws -> [TodayHealthMetric: HealthTrend] {
    try await store.previewTrends(in: interval, calendar: calendar)
  }

  /// The live chart reads the persisted projection only after this session has checked its visibility.
  public func trend(
    for metric: TodayHealthMetric,
    in interval: DateInterval,
    calendar: Calendar
  ) async throws -> HealthTrend {
    try Task.checkCancellation()
    guard let previous = verified[metric]?.projection, previous.timeZone == calendar.timeZone,
          previous.window.start == interval.start,
          interval.halfOpenRange.contains(previous.window.end)
    else {
      throw AppleHealthError.queryFailed
    }
    return try await store.trend(for: metric)
  }

  /// The detail chart may only read the part of the day verified by a successful foreground refresh.
  public func measurements(
    for metric: TodayHealthMetric,
    in interval: DateInterval
  ) async throws -> [HealthMeasurement] {
    try Task.checkCancellation()
    guard let window = verified[metric]?.projection.window.intersection(with: interval), window.duration > 0 else {
      return []
    }
    return try await store.measurements(for: metric, in: window)
  }

  /// The first wake day can start asleep before the chart window. Include that evening
  /// only from the verified heart rate import, never from older backfill or another revision.
  public func sleepHeartRateMeasurements(
    in interval: DateInterval,
    revision: UUID
  ) async throws -> [HealthMeasurement] {
    try Task.checkCancellation()
    guard interval.hasFiniteBounds, let heart = verified[.heartRate], heart.revision == revision else {
      throw AppleHealthError.queryFailed
    }
    guard let window = heart.projection.history.intersection(with: interval), window.duration > 0 else {
      return []
    }
    let samples = try await store.measurements(for: .heartRate, in: window)
    try Task.checkCancellation()
    guard verified[.heartRate]?.revision == revision else {
      throw AppleHealthError.queryFailed
    }
    return samples
  }
}

private enum HealthMeasurementRepositoryKey: DependencyKey {
  static let liveValue = HealthMeasurementRepository()
}

public extension DependencyValues {
  var healthMeasurementRepository: HealthMeasurementRepository {
    get { self[HealthMeasurementRepositoryKey.self] }
    set { self[HealthMeasurementRepositoryKey.self] = newValue }
  }
}
