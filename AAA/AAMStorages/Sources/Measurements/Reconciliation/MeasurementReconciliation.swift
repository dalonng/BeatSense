import AANModels
import Foundation
import SwiftData

enum MeasurementReconciliation {
  /// HealthKit can return several entries for a single quantity-series UUID.
  private struct EntryID: Hashable {
    let uuid: UUID
    let ordinal: Int
  }

  static func apply(
    _ changes: HealthMeasurementChanges, in window: MeasurementWindow, context: ModelContext
  ) throws -> [HealthMeasurement] {
    try Task.checkCancellation()
    var incoming: [EntryID: HealthMeasurement] = [:]
    var merged = changes.measurements
    for reading in changes.measurements {
      try Task.checkCancellation()
      try window.validate(reading)
      let id = EntryID(uuid: reading.healthKitUUID, ordinal: reading.ordinal)
      guard incoming.updateValue(reading, forKey: id) == nil else {
        throw HealthMeasurementStore.StoreError.invalidMeasurement
      }
    }

    let rows = try context.fetch(FetchDescriptor(predicate: MeasurementQuery.predicate(for: window)))
    // Most samples are unchanged between foreground refreshes. Avoid rewriting those rows.
    for row in rows {
      try Task.checkCancellation()
      let id = EntryID(uuid: row.healthKitUUID, ordinal: row.ordinal)
      if let reading = incoming[id] {
        if row.measurement(for: window.metric) == reading {
          incoming.removeValue(forKey: id)
        }
      } else if case let .incremental(replaced) = changes.scope, !replaced.contains(row.healthKitUUID) {
        merged.append(row.measurement(for: window.metric))
      } else {
        context.delete(row)
      }
    }
    for reading in incoming.values {
      try Task.checkCancellation()
      context.insert(HealthDataSchemaV2.CardiacMeasurement(reading))
    }
    return merged
  }
}
