import AANModels
import Foundation

extension HealthKitDataSource {
  func canPreviewLongevityMeasurements(
    for metric: TodayHealthMetric, in interval: DateInterval, since cursor: HealthMeasurementCursor
  ) async throws -> Bool {
    try Task.checkCancellation()
    guard metric == .restingHeartRate || metric == .vo2Max,
          let access = try await visibleMeasurementWindow(for: metric, in: interval),
          cursor.window.end > access.visible.start
    else {
      return false
    }
    return MeasurementAnchor.resume(
      cursor, in: interval, earliest: access.earliestAuthorized, recentMetric: metric
    ) != nil
  }

  func longevityMeasurementChanges(
    for metric: TodayHealthMetric, in interval: DateInterval, calendar: Calendar, since cursor: HealthMeasurementCursor?
  ) async throws -> LongevityMeasurementChanges {
    try Task.checkCancellation()
    guard metric == .restingHeartRate || metric == .vo2Max else {
      throw AppleHealthError.queryFailed
    }
    // These sparse metrics need one consistent set of days, even when their changes span several pages.
    let batch = try await measurementBatch(for: metric, in: interval, since: cursor, allPages: true)
    let scope = batch.longevityScope(calendar: calendar)
    var readings: [HealthMeasurement] = []
    switch scope {
    case .fullWindow:
      if case .fullWindow = batch.changes.scope {
        readings = batch.changes.measurements
      } else {
        // A deletion identifies the parent but not its date. The daily cache retains no parent identifiers.
        readings = try await measurements(for: metric, in: interval)
      }
    case let .incremental(days):
      // A backfill can precede an unchanged, later reading on the same local day.
      for range in try Self.dailyIntervals(for: days, in: interval, calendar: calendar) {
        readings += try await measurements(for: metric, in: range)
      }
    }
    readings.sort(using: HealthMeasurement.newestFirst)
    try Task.checkCancellation()
    return LongevityMeasurementChanges(scope: scope, measurements: readings, cursor: batch.changes.cursor)
  }
}

extension HealthKitDataSource.MeasurementBatch {
  func longevityScope(calendar: Calendar) -> LongevityDailyScope {
    guard case .incremental = changes.scope, !hasDeletions else {
      return .fullWindow
    }
    // An empty or future-only page has no visible dates, even when it contains new parent UUIDs.
    return .incremental(days: Set(changes.measurements.map { calendar.startOfDay(for: $0.endDate) }))
  }
}
