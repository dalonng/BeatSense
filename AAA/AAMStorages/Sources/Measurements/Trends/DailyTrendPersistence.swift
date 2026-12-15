import AANModels
import AARFoundation
import Foundation
import SwiftData

enum DailyTrendPersistence {
  private typealias Day = HealthDataSchemaV4.DailyValue

  static func trend(for metric: TodayHealthMetric, in context: ModelContext) throws -> HealthTrend {
    let readings = try rows(for: metric, in: context).map { DailyHealthValue(day: $0.day, value: $0.value) }
    return try HealthTrend(readings: readings, baseline: BaselinePersistence.baseline(for: metric, in: context))
  }

  /// Keep only the current projection. Rebuilding local dates can also change every key after a time zone change.
  static func replace(
    _ readings: [DailyHealthValue], in window: MeasurementWindow, context: ModelContext
  ) throws {
    var pending: [Date: DailyHealthValue] = [:]
    for reading in readings {
      guard window.interval.halfOpenRange.contains(reading.day), reading.value.isFinite,
            pending.updateValue(reading, forKey: reading.day) == nil
      else {
        throw HealthMeasurementStore.StoreError.invalidTrend
      }
    }
    for row in try rows(for: window.metric, in: context) {
      if let reading = pending.removeValue(forKey: row.day) {
        if reading.value != row.value {
          row.value = reading.value
        }
      } else {
        context.delete(row)
      }
    }
    for reading in pending.values {
      context.insert(Day(reading, for: window.metric))
    }
  }

  private static func rows(for metric: TodayHealthMetric, in context: ModelContext) throws -> [Day] {
    let kind = metric.rawValue
    return try context.fetch(FetchDescriptor<Day>(
      predicate: #Predicate { $0.metricRawValue == kind }, sortBy: [SortDescriptor(\.day)]
    ))
  }
}
