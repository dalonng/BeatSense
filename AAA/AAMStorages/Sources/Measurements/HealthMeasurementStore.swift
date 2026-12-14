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

  public func cursor(for metric: TodayHealthMetric) async throws -> HealthMeasurementCursor? {
    try Task.checkCancellation()
    return try await storage.open().read { context in
      try MeasurementCursorPersistence.cursor(for: metric, in: context)
    }
  }

  /// The cursor advances only if the measurements and both derived results commit together.
  public func apply(
    _ changes: HealthMeasurementChanges,
    for metric: TodayHealthMetric,
    in interval: DateInterval,
    timeZone: TimeZone = .current,
    project: @Sendable ([HealthMeasurement]) -> HealthTrend
  ) async throws {
    let window = try MeasurementWindow(metric: metric, interval: interval)
    if let cursor = changes.cursor {
      guard !cursor.anchor.isEmpty, cursor.window == interval, cursor.predicateStart < interval.end else {
        throw StoreError.invalidCursor
      }
    }
    try await storage.open().commit { context in
      try Task.checkCancellation()
      // An empty delta leaves every local day unchanged. A new day or time zone still needs regrouping.
      if case let .incremental(parents) = changes.scope, parents.isEmpty, changes.measurements.isEmpty,
         try MeasurementCursorPersistence.canReuseProjection(for: window, timeZone: timeZone, in: context)
      {
        try MeasurementCursorPersistence.replace(changes.cursor, for: metric, timeZone: timeZone, in: context)
        try Task.checkCancellation()
        return
      }
      let merged = try MeasurementReconciliation.apply(changes, in: window, context: context)
      try Task.checkCancellation()
      let trend = project(merged.sorted(using: [
        SortDescriptor(\.endDate, order: .reverse), SortDescriptor(\.healthKitUUID), SortDescriptor(\.ordinal),
      ]))
      if let baseline = trend.baseline {
        try BaselineValidation.validate(baseline, for: window, measurementCount: merged.count)
      }
      try BaselinePersistence.replace(trend.baseline, for: metric, in: context)
      try DailyTrendPersistence.replace(trend.readings, in: window, context: context)
      try MeasurementCursorPersistence.replace(changes.cursor, for: metric, timeZone: timeZone, in: context)
      try Task.checkCancellation()
    }
  }

  public func trend(for metric: TodayHealthMetric) async throws -> HealthTrend {
    try Task.checkCancellation()
    return try await storage.open().read { context in
      try DailyTrendPersistence.trend(for: metric, in: context)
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
