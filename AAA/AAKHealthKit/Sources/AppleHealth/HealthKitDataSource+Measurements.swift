import AANModels
import Foundation
import HealthKit

extension HealthKitDataSource {
  func measurements(for metric: TodayHealthMetric, in interval: DateInterval) async throws -> [HealthMeasurement] {
    try Task.checkCancellation()
    guard interval.start.timeIntervalSinceReferenceDate.isFinite, interval.end.timeIntervalSinceReferenceDate.isFinite,
          interval.duration.isFinite
    else {
      throw AppleHealthError.queryFailed
    }
    guard interval.duration > 0 else {
      return []
    }
    let store = try availableSession().store
    let type = HealthKitTypes.quantityType(for: metric)
    do {
      let earliest = try await store.earliestAuthorizedSampleDate(for: [type])[type]
      try Task.checkCancellation()
      let start = max(interval.start, earliest ?? interval.start)
      guard start < interval.end else {
        return []
      }
      let visibleInterval = DateInterval(start: start, end: interval.end)
      let samples = try await Self.measurementQuery(for: metric, in: visibleInterval).result(for: store)
      return try await Self.measurements(for: metric, samples: samples, in: visibleInterval, store: store)
    } catch where Task.isCancelled {
      throw CancellationError()
    } catch let error as HKError where error.code == .errorNoData {
      return []
    } catch {
      throw Self.serviceError(for: error, fallback: .queryFailed)
    }
  }

  static func measurementQuery(
    for metric: TodayHealthMetric,
    in interval: DateInterval
  ) -> HKSampleQueryDescriptor<HKQuantitySample> {
    // A condensed parent can span either boundary. Filter its individual entries after expansion.
    let predicate = HKQuery.predicateForSamples(withStart: interval.start, end: interval.end)
    return HKSampleQueryDescriptor(
      predicates: [.quantitySample(type: HealthKitTypes.quantityType(for: metric), predicate: predicate)],
      sortDescriptors: []
    )
  }

  static func measurements(
    for metric: TodayHealthMetric,
    samples: [HKQuantitySample],
    in interval: DateInterval,
    store: HKHealthStore
  ) async throws -> [HealthMeasurement] {
    var result: [HealthMeasurement] = []
    // Limit each series predicate and the temporary per-parent entries during a 30-day read.
    let batchSize = 256
    for start in stride(from: 0, to: samples.count, by: batchSize) {
      try Task.checkCancellation()
      let batch = samples[start ..< min(start + batchSize, samples.count)]
      try await appendMeasurements(for: metric, samples: batch, in: interval, store: store, to: &result)
    }
    try Task.checkCancellation()
    result.sort(using: [
      SortDescriptor(\.endDate, order: .reverse),
      SortDescriptor(\.healthKitUUID),
      SortDescriptor(\.ordinal),
    ])
    try Task.checkCancellation()
    return result
  }

  private static func appendMeasurements(
    for metric: TodayHealthMetric,
    samples: ArraySlice<HKQuantitySample>,
    in interval: DateInterval,
    store: HKHealthStore,
    to measurements: inout [HealthMeasurement]
  ) async throws {
    // Preserve the detailed interval for single-entry heart rate series as well.
    let series = samples.filter { metric == .heartRate || $0.count > 1 }
    var details = try await seriesEntries(for: metric, samples: series, store: store)
    let unit = metric.unit
    for sample in samples {
      try Task.checkCancellation()
      let entries: [QuantityEntry]
      if metric != .heartRate, sample.count == 1 {
        entries = [
          QuantityEntry(
            interval: DateInterval(start: sample.startDate, end: sample.endDate),
            value: sample.quantity.doubleValue(for: unit)
          ),
        ]
      } else {
        // A parent can be deleted or lose visibility between the sample and series queries.
        guard let detail = details.removeValue(forKey: sample.uuid) else {
          continue
        }
        entries = detail.sorted(by: QuantityEntry.precedes)
      }

      for (ordinal, entry) in entries.enumerated()
        where entry.value.isFinite && entry.interval.end >= interval.start && entry.interval.end < interval.end
      {
        measurements.append(entry.measurement(sample: sample, metric: metric, ordinal: ordinal))
      }
    }
  }

  private static func seriesEntries(
    for metric: TodayHealthMetric,
    samples: [HKQuantitySample],
    store: HKHealthStore
  ) async throws -> [UUID: [QuantityEntry]] {
    guard !samples.isEmpty else {
      return [:]
    }
    let ids = Set(samples.map(\.uuid))
    let query = HKQuantitySeriesSampleQueryDescriptor(
      predicate: .quantitySample(
        type: HealthKitTypes.quantityType(for: metric),
        predicate: HKQuery.predicateForObjects(with: ids)
      ),
      options: .includeSample
    )
    var entries: [UUID: [QuantityEntry]] = [:]
    let unit = metric.unit
    do {
      for try await result in query.results(for: store) {
        guard let parent = result.sample, ids.contains(parent.uuid) else {
          throw AppleHealthError.queryFailed
        }
        entries[parent.uuid, default: []].append(QuantityEntry(
          interval: result.dateInterval,
          value: result.quantity.doubleValue(for: unit)
        ))
      }
    } catch let error as HKError where error.code == .errorNoData {
      // Other batches and scalar parents can still have visible readings.
      try Task.checkCancellation()
      return [:]
    }
    // A cancelled sequence can finish normally. Discard its partial result.
    guard !Task.isCancelled else {
      throw CancellationError()
    }
    return entries
  }
}

private struct QuantityEntry {
  let interval: DateInterval
  let value: Double

  static func precedes(_ lhs: Self, _ rhs: Self) -> Bool {
    if lhs.interval.end != rhs.interval.end {
      return lhs.interval.end < rhs.interval.end
    }
    if lhs.interval.start != rhs.interval.start {
      return lhs.interval.start < rhs.interval.start
    }
    return lhs.value.bitPattern < rhs.value.bitPattern
  }

  func measurement(sample: HKQuantitySample, metric: TodayHealthMetric, ordinal: Int) -> HealthMeasurement {
    HealthMeasurement(
      metric: metric,
      healthKitUUID: sample.uuid,
      ordinal: ordinal,
      startDate: interval.start,
      endDate: interval.end,
      value: value,
      sourceIdentifier: sample.sourceRevision.source.bundleIdentifier,
      deviceIdentifier: sample.device?.localIdentifier ?? sample.sourceRevision.productType
    )
  }
}

private extension TodayHealthMetric {
  var unit: HKUnit {
    switch self {
    case .heartRate, .respiratoryRate, .restingHeartRate: HKUnit.count().unitDivided(by: .minute())
    case .bloodOxygen: .percent()
    case .heartRateVariability: .secondUnit(with: .milli)
    }
  }
}
