import AANModels
import Foundation
import SwiftData

enum MeasurementQuery {
  typealias Measurement = HealthDataSchemaV2.CardiacMeasurement

  static func predicate(for window: MeasurementWindow) -> Predicate<Measurement> {
    let kind = window.metric.rawValue
    let start = window.interval.start
    let end = window.interval.end
    return #Predicate { $0.metricRawValue == kind && $0.endDate >= start && $0.endDate < end }
  }

  static func measurements(in window: MeasurementWindow, context: ModelContext) throws -> [HealthMeasurement] {
    try Task.checkCancellation()
    let descriptor = FetchDescriptor(predicate: predicate(for: window), sortBy: [
      SortDescriptor(\.endDate, order: .reverse), SortDescriptor(\.healthKitUUID), SortDescriptor(\.ordinal),
    ])
    return try context.fetch(descriptor).map { row in
      try Task.checkCancellation()
      return row.measurement(for: window.metric)
    }
  }
}
