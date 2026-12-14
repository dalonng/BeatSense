import AANModels
import Foundation
import HealthKit

extension HealthKitDataSource {
  private static let emptyWindow = HealthMeasurementChanges(scope: .fullWindow, measurements: [], cursor: nil)

  func measurementChanges(
    for metric: TodayHealthMetric, in window: DateInterval, since cursor: HealthMeasurementCursor?
  ) async throws -> HealthMeasurementChanges {
    try Task.checkCancellation()
    guard window.start.timeIntervalSinceReferenceDate.isFinite, window.end.timeIntervalSinceReferenceDate.isFinite,
          window.duration.isFinite, window.duration > 0
    else {
      throw AppleHealthError.queryFailed
    }
    let store = try availableSession().store
    let type = HealthKitTypes.quantityType(for: metric)
    do {
      let earliest = try await store.earliestAuthorizedSampleDate(for: [type])[type]
      try Task.checkCancellation()
      let start = max(window.start, earliest ?? window.start)
      guard start < window.end else {
        return Self.emptyWindow
      }
      let visible = DateInterval(start: start, end: window.end)
      // An empty scope only needs a visibility probe, even on launches without a saved anchor.
      var probe = Self.measurementQuery(for: metric, in: visible)
      probe.limit = 1
      guard try await !probe.result(for: store).isEmpty else {
        return Self.emptyWindow
      }
      if let anchor = MeasurementAnchor.resume(cursor, in: window, earliest: earliest) {
        do {
          return try await anchoredChanges(for: metric, in: window, visible: visible, after: anchor, store: store)
        } catch let error as HKError where error.code == .errorInvalidArgument {
          // The store can reject an anchor after a restore. Retry once without it.
          try Task.checkCancellation()
        }
      }
      return try await anchoredChanges(for: metric, in: window, visible: visible, after: nil, store: store)
    } catch where Task.isCancelled {
      throw CancellationError()
    } catch let error as HKError where error.code == .errorNoData {
      return Self.emptyWindow
    } catch {
      throw Self.serviceError(for: error, fallback: .queryFailed)
    }
  }

  private func anchoredChanges(
    for metric: TodayHealthMetric, in window: DateInterval, visible: DateInterval,
    after previous: MeasurementAnchor?, store: HKHealthStore
  ) async throws -> HealthMeasurementChanges {
    let start = previous?.start ?? visible.start
    let limit = 512
    var query = Self.anchoredQuery(for: metric, start: start, anchor: previous?.value, limit: limit)
    var replaced: Set<UUID> = []
    var entries: [UUID: [HealthMeasurement]] = [:]
    var next = previous
    var hasFutureEntries = false
    var hasMore = false
    while true {
      try Task.checkCancellation()
      guard let page = try await Self.page(for: query, store: store) else {
        break
      }
      let count = page.addedSamples.count + page.deletedObjects.count
      guard count == 0 || page.newAnchor != query.anchor else {
        throw AppleHealthError.queryFailed
      }
      let parents = page.addedSamples.filter { $0.endDate >= visible.start }
      let readings = try await Self.measurements(for: metric, samples: parents, in: visible, store: store)
      let grouped = Dictionary(grouping: readings, by: \.healthKitUUID)
      for parent in parents {
        replaced.insert(parent.uuid)
        entries[parent.uuid] = grouped[parent.uuid]
      }
      for deleted in page.deletedObjects {
        replaced.insert(deleted.uuid)
        entries[deleted.uuid] = nil
      }
      // An open-ended predicate may return a parent extending past this refresh. Replay from
      // the preceding page next time so entries beyond the exclusive cutoff are not lost.
      hasFutureEntries = hasFutureEntries || parents.contains { $0.endDate >= visible.end }
      if !hasFutureEntries {
        next = MeasurementAnchor(start: start, value: page.newAnchor)
      }
      guard count >= limit else {
        break
      }
      // Once a future parent is encountered we cannot persist a later anchor. Finish that tail
      // in memory and replay it on the next refresh, as advancing would skip future entries.
      if !hasFutureEntries {
        hasMore = true
        break
      }
      query.anchor = page.newAnchor
    }
    try Task.checkCancellation()
    return try HealthMeasurementChanges(
      scope: previous == nil ? .fullWindow : .incremental(replacedParents: replaced),
      measurements: entries.values.flatMap(\.self), cursor: next?.cursor(in: window), hasMore: hasMore
    )
  }

  private static func anchoredQuery(
    for metric: TodayHealthMetric, start: Date, anchor: HKQueryAnchor?, limit: Int
  ) -> HKAnchoredObjectQueryDescriptor<HKQuantitySample> {
    let predicate = HKQuery.predicateForSamples(withStart: start, end: nil)
    let type = HealthKitTypes.quantityType(for: metric)
    return HKAnchoredObjectQueryDescriptor(
      predicates: [.quantitySample(type: type, predicate: predicate)], anchor: anchor, limit: limit
    )
  }

  private static func page(
    for query: HKAnchoredObjectQueryDescriptor<HKQuantitySample>, store: HKHealthStore
  ) async throws -> HKAnchoredObjectQueryDescriptor<HKQuantitySample>.Result? {
    do {
      return try await query.result(for: store)
    } catch let error as HKError where error.code == .errorNoData {
      // The end of the change stream must not erase previous pages or an unchanged visible window.
      return nil
    }
  }
}
