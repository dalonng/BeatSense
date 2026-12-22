import AANModels
import Foundation
import HealthKit

extension HealthKitDataSource {
  func physicalEffort(in interval: DateInterval) async throws -> [PhysicalEffortSample] {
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
    let type = HealthKitTypes.physicalEffort
    do {
      guard let window = try await queryWindow(for: type, in: interval, store: store) else {
        return []
      }
      var result: [PhysicalEffortSample] = []
      var start = window.visible.start
      // Bound temporary HealthKit objects by elapsed time. The use case handles local day boundaries.
      let pageDuration: TimeInterval = 7 * 24 * 3600
      while start < window.visible.end {
        try Task.checkCancellation()
        let end = min(start.addingTimeInterval(pageDuration), window.visible.end)
        guard end > start else {
          throw AppleHealthError.queryFailed
        }
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end)
        let query = HKSampleQueryDescriptor(
          predicates: [.quantitySample(type: type, predicate: predicate)], sortDescriptors: []
        )
        do {
          let samples = try await query.result(for: store)
          let page = DateInterval(start: start, end: end)
          result += try await Self.physicalEffort(samples: samples, in: page, store: store)
        } catch let error as HKError where error.code == .errorNoData {
          // Missing weeks do not invalidate adjacent pages.
          try Task.checkCancellation()
        }
        start = end
      }
      try Task.checkCancellation()
      return result
    } catch {
      throw Self.serviceError(for: error, fallback: .queryFailed)
    }
  }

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
      guard let window = try await queryWindow(for: type, in: interval, store: store) else {
        return []
      }
      let predicate = Self.measurementPredicate(for: metric, in: window.visible)
      let samples = try await HKSampleQueryDescriptor(predicates: [predicate], sortDescriptors: []).result(for: store)
      return try await Self.measurements(for: metric, samples: samples, in: window.visible, store: store)
    } catch where Task.isCancelled {
      throw CancellationError()
    } catch let error as HKError where error.code == .errorNoData {
      return []
    } catch {
      throw Self.serviceError(for: error, fallback: .queryFailed)
    }
  }

  static func measurementPredicate(
    for metric: TodayHealthMetric,
    in interval: DateInterval
  ) -> HKSamplePredicate<HKQuantitySample> {
    // A condensed parent can span either boundary. Filter its individual entries after expansion.
    let predicate = HKQuery.predicateForSamples(withStart: interval.start, end: interval.end)
    return .quantitySample(type: HealthKitTypes.quantityType(for: metric), predicate: predicate)
  }

  static func measurements(
    for metric: TodayHealthMetric,
    samples: [HKQuantitySample],
    in interval: DateInterval,
    store: HKHealthStore
  ) async throws -> [HealthMeasurement] {
    var result: [HealthMeasurement] = []
    try await readQuantities(
      type: HealthKitTypes.quantityType(for: metric), unit: metric.healthKitUnit, samples: samples, store: store
    ) { sample, ordinal, entry in
      // Discard invalid estimates after assigning ordinals so one zero cannot block the whole import.
      guard entry.interval.end >= interval.start, entry.interval.end < interval.end,
            metric != .vo2Max || metric.isValidMeasurementValue(entry.value)
      else {
        return
      }
      result.append(entry.measurement(sample: sample, metric: metric, ordinal: ordinal))
    }
    result.sort(using: HealthMeasurement.newestFirst)
    try Task.checkCancellation()
    return result
  }

  static func physicalEffort(
    samples: [HKQuantitySample], in interval: DateInterval, store: HKHealthStore
  ) async throws -> [PhysicalEffortSample] {
    let met = HKUnit.kilocalorie().unitDivided(by: .gramUnit(with: .kilo)).unitDivided(by: .hour())
    var result: [PhysicalEffortSample] = []
    try await readQuantities(
      type: HealthKitTypes.physicalEffort, unit: met, samples: samples, store: store
    ) { _, _, entry in
      // An entry crossing a page boundary contributes only its measured time in this page.
      guard entry.value > 0, let visible = entry.interval.intersection(with: interval), visible.duration > 0 else {
        return
      }
      result.append(PhysicalEffortSample(interval: visible, mets: entry.value))
    }
    return result
  }

  private static func readQuantities(
    type: HKQuantityType,
    unit: HKUnit,
    samples: [HKQuantitySample],
    store: HKHealthStore,
    consume: (HKQuantitySample, Int, QuantityEntry) -> Void
  ) async throws {
    // Limit each series predicate and the temporary per-parent entries.
    let batchSize = 256
    let expandSingles = type == HealthKitTypes.heartRate
    for start in stride(from: 0, to: samples.count, by: batchSize) {
      try Task.checkCancellation()
      let batch = samples[start ..< min(start + batchSize, samples.count)]
      // Preserve the detailed interval for single-entry heart rate series as well.
      let series = batch.filter { expandSingles || $0.count > 1 }
      var details = try await seriesEntries(type: type, unit: unit, samples: series, store: store)
      for sample in batch {
        try Task.checkCancellation()
        if !expandSingles, sample.count == 1 {
          let entry = QuantityEntry(
            interval: DateInterval(start: sample.startDate, end: sample.endDate),
            value: sample.quantity.doubleValue(for: unit)
          )
          if entry.value.isFinite {
            consume(sample, 0, entry)
          }
        } else if let detail = details.removeValue(forKey: sample.uuid) {
          // A parent can be deleted or lose visibility between the sample and series queries.
          let entries = detail.sorted(by: QuantityEntry.precedes)
          for (ordinal, entry) in entries.enumerated() where entry.value.isFinite {
            consume(sample, ordinal, entry)
          }
        }
      }
    }
    try Task.checkCancellation()
  }

  private static func seriesEntries(
    type: HKQuantityType,
    unit: HKUnit,
    samples: [HKQuantitySample],
    store: HKHealthStore
  ) async throws -> [UUID: [QuantityEntry]] {
    guard !samples.isEmpty else {
      return [:]
    }
    let ids = Set(samples.map(\.uuid))
    let query = HKQuantitySeriesSampleQueryDescriptor(
      predicate: .quantitySample(
        type: type,
        predicate: HKQuery.predicateForObjects(with: ids)
      ),
      options: .includeSample
    )
    var entries: [UUID: [QuantityEntry]] = [:]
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
      deviceIdentifier: sample.sourceRevision.productType
    )
  }
}
