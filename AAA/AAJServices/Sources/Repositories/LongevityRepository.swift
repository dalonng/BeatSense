import AAKHealthKit
import AAMStorages
import AANModels
import AARFoundation
import Dependencies
import Foundation

/// Each six-month projection has its own anchor, independent of Today, Trends and history backfill.
public struct LongevityRepository: Sendable {
  @Dependency(\.appleHealthClient) private var appleHealth
  private static let dailySync = HealthSyncQueue<[Date: Double]>()
  private static let sleepSync = HealthSyncQueue<[Date: LongevitySleepDay]>()
  private let store = LongevityStore.shared

  public init() {}

  public func referenceSex() async throws -> FitnessReferenceSex? {
    try await appleHealth.referenceSex()
  }

  public func ageInMonths(asOf date: Date, timeZone: TimeZone) async throws -> Int? {
    try await appleHealth.ageInMonths(asOf: date, timeZone: timeZone)
  }

  public func observePhysicalEffort(_ consume: @Sendable () async -> Void) async throws {
    try await appleHealth.observePhysicalEffort(consume)
  }

  public func cachedDaily(
    for metric: LongevityDailyMetric, in interval: DateInterval, calendar: Calendar
  ) async throws -> [Date: Double]? {
    let stored = try await readCache { try await store.readDaily(for: metric) }
    guard let base = stored?.usable(in: interval, calendar: calendar), !base.daily.isEmpty else {
      return nil
    }
    let visible: Bool = if let measurement = metric.measurement {
      try await appleHealth.canPreviewLongevityMeasurements(
        for: measurement, in: interval, since: base.cursor
      )
    } else {
      try await appleHealth.canPreviewPhysicalEffort(in: interval, since: base.cursor)
    }
    try Task.checkCancellation()
    return visible ? base.daily : nil
  }

  public func synchronizeMeasurements(
    for metric: LongevityDailyMetric, in interval: DateInterval, calendar: Calendar,
    project: @escaping @Sendable (TodayHealthMetric, [HealthMeasurement]) -> [Date: Double]
  ) async throws -> [Date: Double] {
    guard let measurement = metric.measurement else {
      throw AppleHealthError.queryFailed
    }
    return try await synchronizeDaily(for: metric, in: interval, calendar: calendar) { cursor in
      let changes = try await appleHealth.longevityMeasurementChanges(
        for: measurement, in: interval, calendar: calendar, since: cursor
      )
      try Task.checkCancellation()
      return DailyUpdate(
        scope: changes.scope, projected: project(measurement, changes.measurements), cursor: changes.cursor
      )
    }
  }

  public func synchronizeHeartPoints(
    in interval: DateInterval, calendar: Calendar,
    project: @escaping @Sendable ([PhysicalEffortSample]) throws -> [Date: Double]
  ) async throws -> [Date: Double] {
    try await synchronizeDaily(for: .heartPoints, in: interval, calendar: calendar) { cursor in
      let changes = try await appleHealth.physicalEffortChanges(in: interval, calendar: calendar, since: cursor)
      return try DailyUpdate(scope: changes.scope, projected: project(changes.samples), cursor: changes.cursor)
    }
  }

  private struct DailyUpdate: Sendable {
    let scope: LongevityDailyScope
    let projected: [Date: Double]
    let cursor: HealthMeasurementCursor?
  }

  private func synchronizeDaily(
    for metric: LongevityDailyMetric, in interval: DateInterval, calendar: Calendar,
    updates: @escaping @Sendable (HealthMeasurementCursor?) async throws -> DailyUpdate
  ) async throws -> [Date: Double] {
    try await Self.dailySync.run(.longevity(metric), at: interval.end, calendar: calendar) {
      // Another scene may have committed since the preview. Always resume inside the queue.
      let stored = try await readCache { try await store.readDaily(for: metric) }
      let base = stored?.usable(in: interval, calendar: calendar)
      let changes = try await updates(base?.cursor)
      try Task.checkCancellation()
      // A later cutoff alone doesn't change the projection or its resume point.
      if let base, changes.scope == .incremental(days: []),
         base.cursor.window.start == interval.start, base.cursor.anchor == changes.cursor?.anchor
      {
        return base.daily
      }
      let daily = try Self.mergeDaily(base: base, scope: changes.scope, projected: changes.projected)
      let next = changes.cursor.map {
        LongevityDailyCache(
          daily: daily, cursor: $0, calendarIdentifier: String(describing: calendar.identifier),
          timeZoneIdentifier: calendar.timeZone.identifier
        )
      }
      if stored != next {
        try await writeCache { try await store.replaceDaily(next, for: metric) }
      }
      return daily
    }
  }

  static func mergeDaily(
    base: LongevityDailyCache?, scope: LongevityDailyScope, projected: [Date: Double]
  ) throws -> [Date: Double] {
    switch scope {
    case .fullWindow:
      return projected
    case let .incremental(days):
      guard let base, projected.keys.allSatisfy(days.contains) else {
        throw AppleHealthError.queryFailed
      }
      var daily = base.daily
      for day in days {
        daily[day] = projected[day]
      }
      return daily
    }
  }

  public func cachedSleep(in interval: DateInterval, calendar: Calendar) async throws -> [Date: LongevitySleepDay]? {
    let stored = try await readCache { try await store.readSleep() }
    guard let base = stored?.usable(in: interval, calendar: calendar), !base.daily.isEmpty,
          try await appleHealth.canPreviewLongevitySleep(in: interval, calendar: calendar, since: base.cursor)
    else {
      return nil
    }
    try Task.checkCancellation()
    return base.daily
  }

  public func synchronizeSleep(
    in interval: DateInterval, calendar: Calendar,
    project: @escaping @Sendable ([SleepSummary]) -> [Date: LongevitySleepDay]
  ) async throws -> [Date: LongevitySleepDay] {
    try await Self.sleepSync.run(.longevitySleep, at: interval.end, calendar: calendar) {
      let stored = try await readCache { try await store.readSleep() }
      let base = stored?.usable(in: interval, calendar: calendar)
      let changes = try await appleHealth.sleepChanges(in: interval, calendar: calendar, since: base?.cursor)
      try Task.checkCancellation()
      let daily = try Self.mergeSleep(base: base, batches: changes.batches, project: project)
      let next = changes.cursor.map {
        LongevitySleepCache(daily: daily, cursor: $0, calendarIdentifier: String(describing: calendar.identifier))
      }
      if stored != next {
        try await writeCache { try await store.replaceSleep(next) }
      }
      return daily
    }
  }

  static func mergeSleep(
    base: LongevitySleepCache?, batches: [SleepHistoryChanges.Batch],
    project: ([SleepSummary]) -> [Date: LongevitySleepDay]
  ) throws -> [Date: LongevitySleepDay] {
    var daily = base?.daily ?? [:]
    for batch in batches {
      try Task.checkCancellation()
      // A corrected session can move to another wake day or disappear altogether.
      daily = daily.filter { !batch.wakeDays.contains($0.key) }
      for (day, night) in project(batch.summaries) where batch.wakeDays.contains(day) {
        daily[day] = night
      }
    }
    return daily
  }

  private func readCache<Value: Sendable>(_ read: () async throws -> Value?) async throws -> Value? {
    try Task.checkCancellation()
    do {
      return try await read()
    } catch {
      try Task.checkCancellation()
      AppLogging.logger(category: "Longevity").error("Cache read failed, code \((error as NSError).code).")
      return nil
    }
  }

  private func writeCache(_ write: () async throws -> Void) async throws {
    try Task.checkCancellation()
    do {
      try await write()
    } catch {
      try Task.checkCancellation()
      // A disposable cache failure must not hide values just verified by HealthKit.
      AppLogging.logger(category: "Longevity").error("Cache write failed, code \((error as NSError).code).")
    }
  }
}

private extension LongevityDailyMetric {
  var measurement: TodayHealthMetric? {
    switch self {
    case .restingHeartRate: .restingHeartRate
    case .vo2Max: .vo2Max
    case .heartPoints: nil
    }
  }
}

extension LongevityDailyCache {
  /// Trim before preview and merge so the rolling three-month periods never include expired days.
  func usable(in interval: DateInterval, calendar: Calendar) -> Self? {
    guard calendarIdentifier == String(describing: calendar.identifier),
          timeZoneIdentifier == calendar.timeZone.identifier,
          cursor.window.start <= interval.start, cursor.window.end > interval.start,
          cursor.window.end <= interval.end
    else {
      return nil
    }
    return Self(
      daily: daily.filter { $0.key >= interval.start && $0.key < interval.end },
      cursor: cursor, calendarIdentifier: calendarIdentifier, timeZoneIdentifier: timeZoneIdentifier
    )
  }
}

extension LongevitySleepCache {
  func usable(in interval: DateInterval, calendar: Calendar) -> Self? {
    // Sleep queries also cover the night before the first wake day. That extra day
    // belongs to the deletion index only and cannot enter either comparison period.
    let window = cursor.query.window
    guard calendarIdentifier == String(describing: calendar.identifier),
          cursor.timeZone == calendar.timeZone,
          window.start < interval.start, window.end > interval.start, window.end <= interval.end
    else {
      return nil
    }
    return Self(
      daily: daily.filter { $0.key >= interval.start && $0.key < interval.end },
      cursor: cursor, calendarIdentifier: calendarIdentifier
    )
  }
}
