import AAKHealthKit
import AAMStorages
import AANModels
import Dependencies
import Foundation

/// Serializes overlapping windows for the same metric while allowing different metrics to refresh independently.
public actor HealthMeasurementRepository {
  public struct SyncTiming: Sendable, Equatable {
    public let acquire: Duration
    public let cursor: Duration
    public let healthKit: Duration
    public let commit: Duration
    public let pages: Int
    public let didChange: Bool
  }

  @Dependency(\.appleHealthClient) private var appleHealth
  private let store: HealthMeasurementStore
  private var waiting: [TodayHealthMetric: [CheckedContinuation<Void, Never>]] = [:]
  private var verified: [TodayHealthMetric: (window: DateInterval, timeZone: TimeZone)] = [:]

  public init(store: HealthMeasurementStore = .shared) {
    self.store = store
  }

  /// HealthKit reads are serialized per metric, including the cursor read and its atomic commit.
  @discardableResult
  public func synchronize(
    _ metric: TodayHealthMetric,
    in interval: DateInterval,
    calendar: Calendar,
    project: @Sendable ([HealthMeasurement]) -> HealthTrend
  ) async throws -> SyncTiming {
    try Task.checkCancellation()
    guard interval.start.timeIntervalSinceReferenceDate.isFinite,
          interval.end.timeIntervalSinceReferenceDate.isFinite, interval.duration.isFinite, interval.duration > 0,
          let history = HealthHistory.interval(through: interval.end, calendar: calendar),
          interval.start >= history.start
    else {
      throw AppleHealthError.queryFailed
    }
    let acquireStart = ContinuousClock.now
    await acquire(metric)
    defer { release(metric) }
    let acquireDuration = acquireStart.duration(to: .now)
    let timing = try await syncPages(
      metric,
      in: history,
      interval: interval,
      timeZone: calendar.timeZone,
      project: project
    )
    verified[metric] = (interval, calendar.timeZone)
    await scheduleBackfill(for: metric, before: history.start, timeZone: calendar.timeZone)
    return SyncTiming(
      acquire: acquireDuration,
      cursor: timing.cursor,
      healthKit: timing.healthKit,
      commit: timing.commit,
      pages: timing.pages,
      didChange: timing.didChange
    )
  }

  private func syncPages(
    _ metric: TodayHealthMetric,
    in history: DateInterval,
    interval: DateInterval,
    timeZone: TimeZone,
    project: @Sendable ([HealthMeasurement]) -> HealthTrend
  ) async throws -> SyncTiming {
    try Task.checkCancellation()
    let cursorStart = ContinuousClock.now
    var cursor = try await store.resumeCursor(for: metric)
    let cursorDuration = cursorStart.duration(to: .now)
    // Older builds stored the last respiratory rate each day. Recompute from local samples on the
    // first verified sync per launch until a persisted projection version can distinguish daily means.
    let allowProjectionReuse = metric != .respiratoryRate || verified[metric] != nil
    // The 90-day history and 30-day projection have different lifetimes. A V4/V5 30-day
    // cursor cannot cover the earlier start, so HealthKit rebuilds that metric once.
    var started = false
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
        guard let next = changes.cursor, next.anchor != cursor?.anchor else {
          throw AppleHealthError.queryFailed
        }
        // A rejected anchor may restart once per refresh, never indefinitely in the paging loop.
        if case .fullWindow = changes.scope, started {
          throw AppleHealthError.queryFailed
        }
        cursor = next
        started = true
      }
      let commitStart = ContinuousClock.now
      let pageChanged = try await store.apply(
        changes,
        for: metric,
        in: history,
        timeZone: timeZone,
        projectingFrom: interval.start,
        allowProjectionReuse: allowProjectionReuse,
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
          didChange: didChange
        )
      }
    }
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

  /// The chart reads the persisted projection only after this session has checked its visibility.
  public func trend(
    for metric: TodayHealthMetric,
    in interval: DateInterval,
    calendar: Calendar
  ) async throws -> HealthTrend {
    try Task.checkCancellation()
    guard let previous = verified[metric], previous.timeZone == calendar.timeZone,
          previous.window.start == interval.start,
          previous.window.end >= interval.start, previous.window.end < interval.end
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
    guard let window = verified[metric]?.window.intersection(with: interval), window.duration > 0 else {
      return []
    }
    return try await store.measurements(for: metric, in: window)
  }

  /// An actor alone permits another refresh to enter while HealthKit is suspended. Transfer ownership in FIFO order.
  private func acquire(_ metric: TodayHealthMetric) async {
    guard waiting[metric] != nil else {
      waiting[metric] = []
      return
    }
    await withCheckedContinuation { continuation in
      waiting[metric, default: []].append(continuation)
    }
  }

  private func release(_ metric: TodayHealthMetric) {
    guard waiting[metric]?.isEmpty == false else {
      waiting[metric] = nil
      return
    }
    waiting[metric]?.removeFirst().resume()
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
