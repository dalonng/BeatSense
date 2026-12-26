import AANModels
import Foundation

public struct HealthMeasurementStore: Sendable {
  public static let shared = HealthMeasurementStore(storage: .shared)

  public enum StoreError: Error, Equatable {
    case invalidInterval
    case invalidMeasurement
    case invalidBaseline
    case invalidTrend
    case invalidCursor
  }

  let storage: HealthDataStore

  /// Reconciles a complete successful query. An empty batch clears the window.
  /// Only the transaction that updates the source measurements may change their baseline.
  public func replace(
    _ measurements: [HealthMeasurement],
    for metric: TodayHealthMetric,
    in interval: DateInterval,
    baseline: PersonalHealthBaseline? = nil
  ) async throws {
    let changes = HealthMeasurementChanges(scope: .fullWindow, measurements: measurements, cursor: nil)
    try await apply(changes, for: metric, in: interval) { _ in
      HealthTrend(readings: [], baseline: baseline)
    }
  }

  public func cursor(
    for metric: TodayHealthMetric, scope: HistorySyncScope = .recent
  ) async throws -> HealthMeasurementCursor? {
    try Task.checkCancellation()
    return try await storage.open().read { context in
      try MeasurementCursorPersistence.cursor(for: metric, scope: scope, in: context)
    }
  }

  /// Commit a page of older series immediately. The chart and baseline are owned
  /// exclusively by the recent sync, so no archive-wide staging or projection is needed.
  public func applyOlderPage(
    _ changes: HealthMeasurementChanges,
    for metric: TodayHealthMetric,
    before cutoff: Date,
    timeZone: TimeZone
  ) async throws {
    guard let cursor = changes.cursor, !cursor.anchor.isEmpty, cursor.window.end == cutoff,
          cursor.window.start < cutoff, cursor.predicateStart == cursor.window.start,
          case let .incremental(parents) = changes.scope,
          changes.measurements.allSatisfy({ parents.contains($0.healthKitUUID) })
    else {
      throw StoreError.invalidCursor
    }
    let window = try MeasurementWindow(metric: metric, interval: cursor.window)
    try await storage.open().commit { context in
      if !parents.isEmpty {
        _ = try MeasurementReconciliation.apply(changes, in: window, projectingFrom: cutoff, context: context)
      }
      try MeasurementCursorPersistence.replace(
        cursor, for: metric, timeZone: timeZone, scope: .older, in: context
      )
      try Task.checkCancellation()
    }
  }

  /// A partially received window has its own checkpoint. Never expose it to a chart read.
  public func resumeCursor(for metric: TodayHealthMetric) async throws -> HealthMeasurementCursor? {
    try Task.checkCancellation()
    return try await storage.open().read { context in
      try MeasurementImport.cursor(for: metric, in: context) ?? MeasurementCursorPersistence.cursor(
        for: metric,
        in: context
      )
    }
  }

  /// The published cursor advances only when the final page and the projections commit together.
  /// Disable projection reuse when an empty delta must still apply a new aggregation to saved measurements.
  /// Keep newest-first ordering unless the projection explicitly accepts arbitrary input order.
  /// Returns `false` when an empty delta reuses the existing local projection without modifying measurements.
  @discardableResult
  public func apply(
    _ changes: HealthMeasurementChanges,
    for metric: TodayHealthMetric,
    in interval: DateInterval,
    timeZone: TimeZone = .current,
    projectingFrom firstDay: Date? = nil,
    allowProjectionReuse: Bool = true,
    requiresNewestFirst: Bool = true,
    trace: MeasurementSyncTrace? = nil,
    project: @Sendable ([HealthMeasurement]) -> HealthTrend
  ) async throws -> Bool {
    let window = try MeasurementWindow(metric: metric, interval: interval)
    if let cursor = changes.cursor {
      guard !cursor.anchor.isEmpty, cursor.window == interval, cursor.predicateStart < interval.end else {
        throw StoreError.invalidCursor
      }
    }
    let start = firstDay ?? interval.start
    guard start >= interval.start, start <= interval.end else {
      throw StoreError.invalidInterval
    }
    let database = try await storage.open()
    // Exclude opening the container from the hop to the database executor.
    let queuedAt = trace?.now()
    return try await database.commit(trace: trace, queuedAt: queuedAt) { context in
      trace?.page()
      try Task.checkCancellation()
      if changes.hasMore {
        try MeasurementImport.stage(changes, in: window, context: context)
        return true
      }
      let complete = try MeasurementImport.finish(changes, in: window, context: context, trace: trace)
      trace?.input(complete)
      // An empty delta leaves every local day unchanged. A new day or time zone still needs regrouping.
      if allowProjectionReuse, case let .incremental(parents) = complete.scope,
         parents.isEmpty, complete.measurements.isEmpty,
         try MeasurementCursorPersistence.canReuseProjection(for: window, timeZone: timeZone, in: context)
      {
        try MeasurementCursorPersistence.replace(complete.cursor, for: metric, timeZone: timeZone, in: context)
        try Task.checkCancellation()
        return false
      }
      let reconciling = trace?.now()
      let merged = try MeasurementReconciliation.apply(
        complete, in: window, projectingFrom: start, context: context, trace: trace
      )
      trace?.finish(.reconciliation, since: reconciling)
      try Task.checkCancellation()
      let trend = project(Self.projectionInput(merged, requiresNewestFirst: requiresNewestFirst, trace: trace))
      if let baseline = trend.baseline {
        try BaselineValidation.validate(baseline, for: window, measurementCount: merged.count)
      }
      try BaselinePersistence.replace(trend.baseline, for: metric, in: context)
      try DailyTrendPersistence.replace(trend.readings, in: window, context: context)
      try MeasurementCursorPersistence.replace(complete.cursor, for: metric, timeZone: timeZone, in: context)
      try Task.checkCancellation()
      return true
    }
  }

  private static func projectionInput(
    _ measurements: [HealthMeasurement],
    requiresNewestFirst: Bool,
    trace: MeasurementSyncTrace?
  ) -> [HealthMeasurement] {
    trace?.projected(measurements.count, skippedSort: !requiresNewestFirst)
    guard requiresNewestFirst else {
      return measurements
    }
    let sorting = trace?.now()
    let ordered = measurements.sorted(using: HealthMeasurement.newestFirst)
    trace?.finish(.sort, since: sorting)
    return ordered
  }

  public func trend(for metric: TodayHealthMetric) async throws -> HealthTrend {
    try Task.checkCancellation()
    return try await storage.open().read { context in
      try DailyTrendPersistence.trend(for: metric, in: context)
    }
  }

  /// Read only committed chart data and its cursor together, without loading any raw measurements.
  public func previewTrends(
    in interval: DateInterval, calendar: Calendar
  ) async throws -> [TodayHealthMetric: HealthTrend] {
    try Task.checkCancellation()
    guard interval.hasFiniteBounds, interval.duration > 0 else {
      return [:]
    }
    return try await storage.open().read { context in
      var result: [TodayHealthMetric: HealthTrend] = [:]
      for metric in TodayHealthMetric.allCases {
        try Task.checkCancellation()
        guard let cutoff = try MeasurementCursorPersistence.previewCutoff(
          for: metric, in: interval, timeZone: calendar.timeZone, context: context
        ) else {
          continue
        }
        let stored = try DailyTrendPersistence.trend(for: metric, in: context)
        let readings = stored.readings.filter {
          $0.day >= interval.start && $0.day < cutoff && calendar.startOfDay(for: $0.day) == $0.day
        }
        // Historical days can overlap the new window, but yesterday's baseline belongs to yesterday.
        let baseline = calendar.isDate(cutoff, inSameDayAs: interval.end) ? stored.baseline : nil
        result[metric] = HealthTrend(readings: readings, baseline: baseline)
      }
      return result
    }
  }

  /// Returns saved readings ending in [start, end), newest first.
  public func measurements(
    for metric: TodayHealthMetric,
    in interval: DateInterval
  ) async throws -> [HealthMeasurement] {
    let window = try MeasurementWindow(metric: metric, interval: interval)
    return try await storage.open().read { context in
      try MeasurementQuery.measurements(in: window, context: context)
    }
  }

  public func baseline(for metric: TodayHealthMetric) async throws -> PersonalHealthBaseline? {
    try Task.checkCancellation()
    return try await storage.open().read { context in
      try BaselinePersistence.baseline(for: metric, in: context)
    }
  }
}
