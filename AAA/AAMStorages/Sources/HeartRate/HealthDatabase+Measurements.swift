import AANModels
import Foundation
import SwiftData

extension HealthDatabase {
  private typealias Measurement = HealthDataSchemaV2.CardiacMeasurement

  /// HealthKit can return several entries for a single quantity-series UUID.
  private struct EntryID: Hashable {
    let uuid: UUID
    let ordinal: Int
  }

  func replaceMeasurements(
    _ measurements: [HealthMeasurement], for metric: TodayHealthMetric, in interval: DateInterval
  ) throws {
    try Task.checkCancellation()
    var incoming = Set<EntryID>()
    for reading in measurements {
      try Task.checkCancellation()
      let duration = reading.endDate.timeIntervalSince(reading.startDate)
      guard reading.metric == metric, reading.ordinal >= 0,
            duration.isFinite, duration >= 0, reading.endDate >= interval.start, reading.endDate < interval.end,
            reading.value.isFinite, metric == .heartRate ? reading.value > 0 : reading.value >= 0,
            incoming.insert(EntryID(uuid: reading.healthKitUUID, ordinal: reading.ordinal)).inserted
      else {
        throw HealthDataStore.StoreError.invalidMeasurement
      }
    }
    try commit {
      let rows = try modelContext.fetch(FetchDescriptor(predicate: Self.predicate(for: metric, in: interval)))
      for row in rows where !incoming.contains(EntryID(uuid: row.healthKitUUID, ordinal: row.ordinal)) {
        modelContext.delete(row)
      }
      for reading in measurements {
        try Task.checkCancellation()
        modelContext.insert(Measurement(reading))
      }
      try Task.checkCancellation()
    }
  }

  func measurements(for metric: TodayHealthMetric, in interval: DateInterval) throws -> [HealthMeasurement] {
    try Task.checkCancellation()
    let descriptor = FetchDescriptor(predicate: Self.predicate(for: metric, in: interval), sortBy: [
      SortDescriptor(\.endDate, order: .reverse), SortDescriptor(\.healthKitUUID), SortDescriptor(\.ordinal),
    ])
    return try modelContext.fetch(descriptor).map { row in
      try Task.checkCancellation()
      return row.measurement(for: metric)
    }
  }

  private static func predicate(for metric: TodayHealthMetric, in interval: DateInterval) -> Predicate<Measurement> {
    let kind = metric.rawValue
    let start = interval.start
    let end = interval.end
    return #Predicate { $0.metricRawValue == kind && $0.endDate >= start && $0.endDate < end }
  }
}
