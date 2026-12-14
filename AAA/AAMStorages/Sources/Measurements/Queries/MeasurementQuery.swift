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

  static func predicate(
    for window: MeasurementWindow, scope: HealthMeasurementChanges.Scope, projectingFrom firstDay: Date
  ) -> Predicate<Measurement> {
    guard case let .incremental(parents) = scope, firstDay > window.interval.start else {
      return predicate(for: window)
    }
    let kind = window.metric.rawValue
    let start = window.interval.start
    let end = window.interval.end
    if firstDay == end {
      // Older imports touch only the parent UUIDs in this page. Avoid scanning years of heart rate data.
      let ids = Array(parents)
      return #Predicate {
        $0.metricRawValue == kind && ids.contains($0.healthKitUUID) && $0.endDate >= start && $0.endDate < end
      }
    }
    guard parents.count <= 512 else {
      return predicate(for: window)
    }
    let ids = Array(parents)
    return #Predicate {
      $0.metricRawValue == kind && $0.endDate >= start && $0.endDate < end &&
        ($0.endDate >= firstDay || ids.contains($0.healthKitUUID))
    }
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
