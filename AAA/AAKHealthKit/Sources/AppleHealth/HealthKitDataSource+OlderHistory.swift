import AANModels
import Foundation
import HealthKit

extension HealthKitDataSource {
  /// The recent sync owns [cutoff, now). Expand only older entries, including the older
  /// part of a condensed series crossing the boundary. Never project this page into Today.
  func olderMeasurements(
    for metric: TodayHealthMetric, before cutoff: Date, since cursor: HealthMeasurementCursor?, allowRestart: Bool
  ) async throws -> HealthMeasurementChanges? {
    let type = HealthKitTypes.quantityType(for: metric)
    let store = try availableSession().store
    do {
      guard let page = try await olderPage(
        for: type,
        before: cutoff,
        since: cursor,
        allowRestart: allowRestart,
        matching: {
          .quantitySample(type: type, predicate: $0)
        }
      ) else {
        return nil
      }
      let deleted = Set(page.result.deletedObjects.map(\.uuid))
      let parents = page.result.addedSamples.filter { $0.startDate < cutoff && !deleted.contains($0.uuid) }
      let readings = try await Self.measurements(
        for: metric, samples: parents, in: page.cursor.window, store: store
      )
      return HealthMeasurementChanges(
        scope: .incremental(replacedParents: deleted.union(parents.map(\.uuid))),
        measurements: readings, cursor: page.cursor, hasMore: page.hasMore
      )
    } catch {
      throw Self.serviceError(for: error, fallback: .queryFailed)
    }
  }

  func olderSleep(
    before cutoff: Date, calendar: Calendar, since cursor: SleepHistoryCursor?, allowRestart: Bool
  ) async throws -> (changes: SleepHistoryChanges, hasMore: Bool)? {
    let type = HealthKitTypes.sleepAnalysis
    guard cutoff.timeIntervalSinceReferenceDate.isFinite, calendar.startOfDay(for: cutoff) == cutoff else {
      throw AppleHealthError.queryFailed
    }
    let previous = cursor?.timeZone == calendar.timeZone ? cursor : nil
    do {
      guard let page = try await olderPage(
        for: type,
        before: cutoff,
        since: previous?.query,
        allowRestart: allowRestart,
        matching: {
          .categorySample(type: type, predicate: $0)
        }
      ) else {
        return nil
      }
      var index = page.resumed ? previous?.sampleDays ?? [:] : [:]
      var changed: Set<Date> = []
      // Keep the day even for recent UUIDs. When the 90-day boundary moves past them,
      // HealthKit will only send their UUID on deletion.
      for sample in page.result.addedSamples {
        let day = calendar.startOfDay(for: sample.endDate)
        index[sample.uuid] = day
        if day <= cutoff {
          changed.insert(day)
        }
      }
      for deletion in page.result.deletedObjects {
        if let day = index.removeValue(forKey: deletion.uuid), day <= cutoff {
          changed.insert(day)
        }
      }
      let window = DateInterval(
        start: calendar.startOfDay(for: page.cursor.window.start), end: cutoff.addingTimeInterval(-1)
      )
      // An anchored page can split a night. Re-read complete nights before replacing any summaries.
      guard let afterCutoffDay = calendar.dateInterval(of: .day, for: cutoff)?.end else {
        throw AppleHealthError.queryFailed
      }
      let batches = try await updatedSleepBatches(
        for: changed, in: window, calendar: calendar, through: afterCutoffDay
      )
      let next = SleepHistoryCursor(query: page.cursor, timeZone: calendar.timeZone, sampleDays: index)
      return (SleepHistoryChanges(batches: batches, cursor: next), page.hasMore)
    } catch {
      throw Self.serviceError(for: error, fallback: .queryFailed)
    }
  }

  static func olderHistoryWindow(before cutoff: Date, permitted: Date, authorized: Date?) -> DateInterval? {
    let start = max(permitted, authorized ?? permitted)
    guard cutoff.timeIntervalSinceReferenceDate.isFinite, start.timeIntervalSinceReferenceDate.isFinite,
          start < cutoff
    else {
      return nil
    }
    return DateInterval(start: start, end: cutoff)
  }

  private struct OlderPage<Sample: HKSample> {
    let result: HKAnchoredObjectQueryDescriptor<Sample>.Result
    let cursor: HealthMeasurementCursor
    let resumed: Bool
    let hasMore: Bool
  }

  private func hasOlderSamples(
    matching predicate: HKSamplePredicate<some HKSample>, store: HKHealthStore
  ) async throws -> Bool {
    let probe = HKSampleQueryDescriptor(predicates: [predicate], sortDescriptors: [], limit: 1)
    do {
      return try await !probe.result(for: store).isEmpty
    } catch let error as HKError where error.code == .errorNoData {
      return false
    }
  }

  /// Keep a stable, open-ended predicate so a late addition or deletion is delivered
  /// even after its day has aged out of the rolling foreground window.
  private func olderPage<Sample: HKSample>(
    for type: HKSampleType, before cutoff: Date, since cursor: HealthMeasurementCursor?, allowRestart: Bool,
    matching: (NSPredicate) -> HKSamplePredicate<Sample>
  ) async throws -> OlderPage<Sample>? {
    try Task.checkCancellation()
    let store = try availableSession().store
    let authorized = try await store.earliestAuthorizedSampleDate(for: [type])[type]
    guard let window = Self.olderHistoryWindow(
      before: cutoff, permitted: store.earliestPermittedSampleDate(), authorized: authorized
    ) else {
      return nil
    }
    let start = window.start
    var anchor = MeasurementAnchor.resume(cursor, in: window, earliest: start)
    if anchor == nil {
      // A changed access date or rejected anchor can trigger one replay per refresh.
      guard allowRestart else {
        throw AppleHealthError.queryFailed
      }
      let probe = matching(HKQuery.predicateForSamples(withStart: start, end: cutoff))
      guard try await hasOlderSamples(matching: probe, store: store) else {
        return nil
      }
    }
    let limit = 512
    let predicate = matching(HKQuery.predicateForSamples(withStart: start, end: nil))
    let result: HKAnchoredObjectQueryDescriptor<Sample>.Result
    do {
      result = try await HKAnchoredObjectQueryDescriptor(
        predicates: [predicate], anchor: anchor?.value, limit: limit
      ).result(for: store)
    } catch let error as HKError where error.code == .errorInvalidArgument && anchor != nil && allowRestart {
      try Task.checkCancellation()
      anchor = nil
      result = try await HKAnchoredObjectQueryDescriptor(
        predicates: [predicate], anchor: nil, limit: limit
      ).result(for: store)
    } catch let error as HKError where error.code == .errorNoData {
      return nil
    }
    try Task.checkCancellation()
    let count = result.addedSamples.count + result.deletedObjects.count
    if result.newAnchor == anchor?.value {
      guard count == 0 else {
        throw AppleHealthError.queryFailed
      }
      return nil
    }
    let next = try MeasurementAnchor(start: start, value: result.newAnchor).cursor(in: window)
    return OlderPage(result: result, cursor: next, resumed: anchor != nil, hasMore: count >= limit)
  }
}
