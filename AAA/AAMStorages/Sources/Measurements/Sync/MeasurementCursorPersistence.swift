import AANModels
import Foundation
import SwiftData

enum MeasurementCursorPersistence {
  private typealias Cursor = HealthDataSchemaV4.MeasurementCursor

  static func cursor(
    for metric: TodayHealthMetric, scope: HistorySyncScope = .recent, in context: ModelContext
  ) throws -> HealthMeasurementCursor? {
    guard let row = try row(for: metric, scope: scope, in: context), !row.anchor.isEmpty,
          row.windowStart < row.windowEnd, row.predicateStart < row.windowEnd
    else {
      return nil
    }
    return HealthMeasurementCursor(
      anchor: row.anchor, predicateStart: row.predicateStart,
      window: DateInterval(start: row.windowStart, end: row.windowEnd)
    )
  }

  static func canReuseProjection(
    for window: MeasurementWindow, timeZone: TimeZone, in context: ModelContext
  ) throws -> Bool {
    guard let previous = try row(for: window.metric, scope: .recent, in: context) else {
      return false
    }
    return previous.windowStart == window.interval.start && previous.windowEnd <= window.interval.end &&
      previous.timeZoneIdentifier == timeZone.identifier
  }

  /// Only a published cursor describes the daily rows. A resumable import may still have pages pending.
  static func previewCutoff(
    for metric: TodayHealthMetric, in interval: DateInterval, timeZone: TimeZone, context: ModelContext
  ) throws -> Date? {
    guard let row = try row(for: metric, scope: .recent, in: context),
          row.timeZoneIdentifier == timeZone.identifier, !row.anchor.isEmpty,
          row.windowStart < row.windowEnd, row.predicateStart < row.windowEnd,
          row.windowEnd > interval.start, row.windowEnd <= interval.end
    else {
      return nil
    }
    return row.windowEnd
  }

  static func replace(
    _ cursor: HealthMeasurementCursor?, for metric: TodayHealthMetric, timeZone: TimeZone,
    scope: HistorySyncScope = .recent, in context: ModelContext
  ) throws {
    if let cursor {
      let saved = Cursor(cursor, for: metric, timeZone: timeZone)
      saved.metricRawValue = scope.key(for: metric.rawValue)
      context.insert(saved)
    } else if let previous = try row(for: metric, scope: scope, in: context) {
      context.delete(previous)
    }
  }

  private static func row(
    for metric: TodayHealthMetric,
    scope: HistorySyncScope,
    in context: ModelContext
  ) throws -> Cursor? {
    let kind = scope.key(for: metric.rawValue)
    var descriptor = FetchDescriptor<Cursor>(predicate: #Predicate { $0.metricRawValue == kind })
    descriptor.fetchLimit = 1
    return try context.fetch(descriptor).first
  }
}
