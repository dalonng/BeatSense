import AANModels
import Foundation
import HealthKit

extension HealthKitDataSource {
  private static let emptyEffort = PhysicalEffortChanges(scope: .fullWindow, samples: [], cursor: nil)

  func canPreviewPhysicalEffort(in interval: DateInterval, since cursor: HealthMeasurementCursor) async throws -> Bool {
    let store = try availableSession().store
    guard let access = try await visibleEffortWindow(in: interval, store: store),
          cursor.window.end > access.visible.start
    else {
      return false
    }
    return PhysicalEffortAnchor.resume(cursor, in: interval, earliest: access.earliestAuthorized) != nil
  }

  func physicalEffortChanges(
    in interval: DateInterval, calendar: Calendar, since cursor: HealthMeasurementCursor?
  ) async throws -> PhysicalEffortChanges {
    let store = try availableSession().store
    guard let access = try await visibleEffortWindow(in: interval, store: store) else {
      return Self.emptyEffort
    }
    do {
      if let previous = PhysicalEffortAnchor.resume(cursor, in: interval, earliest: access.earliestAuthorized) {
        do {
          return try await effortChanges(
            in: interval, visible: access.visible, calendar: calendar, after: previous, store: store
          )
        } catch let error as HKError where error.code == .errorInvalidArgument {
          // A restored HealthKit store can reject an otherwise valid archived anchor. Retry once from scratch.
          try Task.checkCancellation()
        }
      }
      return try await effortChanges(
        in: interval,
        visible: access.visible,
        calendar: calendar,
        after: nil,
        store: store
      )
    } catch {
      throw Self.serviceError(for: error, fallback: .queryFailed)
    }
  }

  private func visibleEffortWindow(in interval: DateInterval, store: HKHealthStore) async throws -> QueryWindow? {
    guard interval.start.timeIntervalSinceReferenceDate.isFinite, interval.end.timeIntervalSinceReferenceDate.isFinite,
          interval.duration.isFinite, interval.duration > 0
    else {
      throw AppleHealthError.queryFailed
    }
    let type = HealthKitTypes.physicalEffort
    do {
      guard let access = try await queryWindow(for: type, in: interval, store: store) else {
        return nil
      }
      let predicate = HKQuery.predicateForSamples(withStart: access.visible.start, end: access.visible.end)
      let probe = HKSamplePredicate<HKQuantitySample>.quantitySample(type: type, predicate: predicate)
      return try await hasVisibleSamples(matching: [probe], store: store) ? access : nil
    } catch let error as HKError where error.code == .errorNoData {
      try Task.checkCancellation()
      return nil
    } catch {
      throw Self.serviceError(for: error, fallback: .queryFailed)
    }
  }

  private func effortChanges(
    in interval: DateInterval, visible: DateInterval, calendar: Calendar,
    after previous: PhysicalEffortAnchor?, store: HKHealthStore
  ) async throws -> PhysicalEffortChanges {
    let start = previous?.query.start ?? visible.start
    let limit = 512
    var query = Self.anchoredQuery(
      for: HealthKitTypes.physicalEffort, start: start, anchor: previous?.query.value, limit: limit
    )
    var plan = try PhysicalEffortQuery(visible: visible, calendar: calendar, previous: previous)
    var samples: [PhysicalEffortSample] = []
    while true {
      try Task.checkCancellation()
      guard let page = try await Self.page(for: query, store: store) else {
        break
      }
      let count = page.addedSamples.count + page.deletedObjects.count
      try plan.record(page.addedSamples, deleted: !page.deletedObjects.isEmpty)
      if plan.usesPageSamples {
        samples += try await Self.physicalEffort(samples: page.addedSamples, in: visible, store: store)
      }
      query.anchor = page.newAnchor
      guard count >= limit else {
        break
      }
    }
    try Task.checkCancellation()
    if !plan.usesPageSamples {
      samples.removeAll()
      for range in try plan.rereadIntervals() {
        samples += try await readEffort(in: range, store: store)
      }
    }
    try Task.checkCancellation()
    let next = query.anchor.map {
      PhysicalEffortAnchor(query: MeasurementAnchor(start: start, value: $0), deferred: plan.deferred)
    }
    return try PhysicalEffortChanges(scope: plan.scope, samples: samples, cursor: next?.cursor(in: interval))
  }

  private func readEffort(in interval: DateInterval, store: HKHealthStore) async throws -> [PhysicalEffortSample] {
    var result: [PhysicalEffortSample] = []
    var start = interval.start
    // Bound temporary objects even when a deletion requires the whole visible window.
    let pageDuration: TimeInterval = 7 * 24 * 3600
    while start < interval.end {
      try Task.checkCancellation()
      let end = min(start.addingTimeInterval(pageDuration), interval.end)
      guard end > start else {
        throw AppleHealthError.queryFailed
      }
      let predicate = HKQuery.predicateForSamples(withStart: start, end: end)
      let query = HKSampleQueryDescriptor(
        predicates: [.quantitySample(type: HealthKitTypes.physicalEffort, predicate: predicate)], sortDescriptors: []
      )
      do {
        HealthKitRequest.record(.samples, target: .physicalEffort)
        let samples = try await query.result(for: store)
        let page = DateInterval(start: start, end: end)
        result += try await Self.physicalEffort(samples: samples, in: page, store: store)
      } catch let error as HKError where error.code == .errorNoData {
        // Missing weeks do not invalidate adjacent pages.
        try Task.checkCancellation()
      }
      start = end
    }
    return result
  }
}
