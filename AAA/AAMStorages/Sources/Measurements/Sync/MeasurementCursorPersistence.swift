import AANModels
import Foundation
import SwiftData

enum MeasurementCursorPersistence {
  private typealias Cursor = HealthDataSchemaV4.MeasurementCursor

  static func cursor(for metric: TodayHealthMetric, in context: ModelContext) throws -> HealthMeasurementCursor? {
    guard let row = try row(for: metric, in: context), !row.anchor.isEmpty,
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
    guard let previous = try row(for: window.metric, in: context) else {
      return false
    }
    return previous.windowStart == window.interval.start && previous.windowEnd <= window.interval.end &&
      previous.timeZoneIdentifier == timeZone.identifier
  }

  static func replace(
    _ cursor: HealthMeasurementCursor?, for metric: TodayHealthMetric, timeZone: TimeZone, in context: ModelContext
  ) throws {
    if let cursor {
      context.insert(Cursor(cursor, for: metric, timeZone: timeZone))
    } else if let previous = try row(for: metric, in: context) {
      context.delete(previous)
    }
  }

  private static func row(for metric: TodayHealthMetric, in context: ModelContext) throws -> Cursor? {
    let kind = metric.rawValue
    var descriptor = FetchDescriptor<Cursor>(predicate: #Predicate { $0.metricRawValue == kind })
    descriptor.fetchLimit = 1
    return try context.fetch(descriptor).first
  }
}
