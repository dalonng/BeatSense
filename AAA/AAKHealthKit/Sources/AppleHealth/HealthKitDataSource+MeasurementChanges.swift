import AANModels
import Foundation
import HealthKit

extension HealthKitDataSource {
  struct MeasurementBatch {
    let changes: HealthMeasurementChanges
    let hasDeletions: Bool

    static let empty = Self(
      changes: .init(scope: .fullWindow, measurements: [], cursor: nil), hasDeletions: false
    )
  }

  func measurementChanges(
    for metric: TodayHealthMetric, in window: DateInterval, since cursor: HealthMeasurementCursor?
  ) async throws -> HealthMeasurementChanges {
    try await measurementBatch(for: metric, in: window, since: cursor, allPages: false).changes
  }

  func visibleMeasurementWindow(for metric: TodayHealthMetric, in window: DateInterval) async throws -> QueryWindow? {
    try Task.checkCancellation()
    guard window.start.timeIntervalSinceReferenceDate.isFinite, window.end.timeIntervalSinceReferenceDate.isFinite,
          window.duration.isFinite, window.duration > 0
    else {
      throw AppleHealthError.queryFailed
    }
    let store = try availableSession().store
    let type = HealthKitTypes.quantityType(for: metric)
    do {
      guard let access = try await queryWindow(for: type, in: window, store: store) else {
        return nil
      }
      let probe = Self.measurementPredicate(for: metric, in: access.visible)
      return try await hasVisibleSamples(matching: [probe], store: store) ? access : nil
    } catch let error as HKError where error.code == .errorNoData {
      try Task.checkCancellation()
      return nil
    } catch {
      throw Self.serviceError(for: error, fallback: .queryFailed)
    }
  }

  func measurementBatch(
    for metric: TodayHealthMetric, in window: DateInterval, since cursor: HealthMeasurementCursor?, allPages: Bool
  ) async throws -> MeasurementBatch {
    guard let access = try await visibleMeasurementWindow(for: metric, in: window) else {
      return .empty
    }
    do {
      if let anchor = MeasurementAnchor.resume(
        cursor, in: window, earliest: access.earliestAuthorized, recentMetric: metric
      ) {
        do {
          return try await anchoredChanges(
            for: metric, in: window, visible: access.visible, after: anchor, allPages: allPages
          )
        } catch let error as HKError where error.code == .errorInvalidArgument {
          // The store can reject an anchor after a restore. Retry once without it.
          try Task.checkCancellation()
        }
      }
      return try await anchoredChanges(for: metric, in: window, visible: access.visible, after: nil, allPages: allPages)
    } catch where Task.isCancelled {
      throw CancellationError()
    } catch let error as HKError where error.code == .errorNoData {
      return .empty
    } catch {
      throw Self.serviceError(for: error, fallback: .queryFailed)
    }
  }

  private func anchoredChanges(
    for metric: TodayHealthMetric, in window: DateInterval, visible: DateInterval,
    after previous: MeasurementAnchor?, allPages: Bool
  ) async throws -> MeasurementBatch {
    let store = try availableSession().store
    let start = previous?.start ?? visible.start
    let limit = 512
    let type = HealthKitTypes.quantityType(for: metric)
    var query = Self.anchoredQuery(for: type, start: start, anchor: previous?.value, limit: limit)
    var replaced: Set<UUID> = []
    var entries: [UUID: [HealthMeasurement]] = [:]
    var next = previous
    var hasFutureEntries = false
    var hasMore = false
    var hasDeletions = false
    while true {
      try Task.checkCancellation()
      guard let page = try await Self.page(for: query, store: store) else {
        break
      }
      let count = page.addedSamples.count + page.deletedObjects.count
      let parents = page.addedSamples.filter { $0.endDate >= visible.start }
      let readings = try await Self.measurements(for: metric, samples: parents, in: visible, store: store)
      let grouped = Dictionary(grouping: readings, by: \.healthKitUUID)
      for parent in parents {
        replaced.insert(parent.uuid)
        entries[parent.uuid] = grouped[parent.uuid]
      }
      for deleted in page.deletedObjects {
        hasDeletions = true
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
      if !allPages, !hasFutureEntries {
        hasMore = true
        break
      }
      query.anchor = page.newAnchor
    }
    try Task.checkCancellation()
    let changes = try HealthMeasurementChanges(
      scope: previous == nil ? .fullWindow : .incremental(replacedParents: replaced),
      measurements: entries.values.flatMap(\.self), cursor: next?.cursor(in: window, recentMetric: metric),
      hasMore: hasMore
    )
    return MeasurementBatch(changes: changes, hasDeletions: hasDeletions)
  }

  static func anchoredQuery(
    for type: HKQuantityType, start: Date, anchor: HKQueryAnchor?, limit: Int
  ) -> HKAnchoredObjectQueryDescriptor<HKQuantitySample> {
    let predicate = HKQuery.predicateForSamples(withStart: start, end: nil)
    return HKAnchoredObjectQueryDescriptor(
      predicates: [.quantitySample(type: type, predicate: predicate)], anchor: anchor, limit: limit
    )
  }

  static func page(
    for query: HKAnchoredObjectQueryDescriptor<HKQuantitySample>, store: HKHealthStore
  ) async throws -> HKAnchoredObjectQueryDescriptor<HKQuantitySample>.Result? {
    do {
      HealthKitRequest.record(.anchoredPage, target: .init(query.predicates))
      let page = try await query.result(for: store)
      try Task.checkCancellation()
      guard page.newAnchor != query.anchor || (page.addedSamples.isEmpty && page.deletedObjects.isEmpty) else {
        throw AppleHealthError.queryFailed
      }
      return page
    } catch let error as HKError where error.code == .errorNoData {
      // The end of the change stream must not erase previous pages or an unchanged visible window.
      return nil
    }
  }
}
