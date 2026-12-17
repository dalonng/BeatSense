import AANModels
import Foundation
import HealthKit

extension HealthKitDataSource {
  struct RecentSleepWindow {
    let history: DateInterval
    let calendar: Calendar
    let refreshToday: Bool

    var query: DateInterval {
      DateInterval(start: calendar.startOfDay(before: history.start), end: history.end)
    }

    /// Merge the upgrade repair with the delta before combining adjacent nights.
    var requiredWakeDays: Set<Date> {
      refreshToday ? [calendar.startOfDay(for: history.end)] : []
    }
  }

  func sleepChanges(
    in history: DateInterval, calendar: Calendar, since cursor: SleepHistoryCursor?, refreshToday: Bool = false
  ) async throws -> SleepHistoryChanges {
    try Task.checkCancellation()
    guard history.start.timeIntervalSinceReferenceDate.isFinite, history.end.timeIntervalSinceReferenceDate.isFinite,
          history.duration.isFinite, history.duration > 0
    else {
      throw AppleHealthError.queryFailed
    }
    let store = try availableSession().store
    let recent = RecentSleepWindow(history: history, calendar: calendar, refreshToday: refreshToday)
    let window = recent.query
    let empty = SleepHistoryChanges(
      batches: [.init(wakeDays: history.start ... history.end, summaries: [])], cursor: nil
    )
    do {
      guard let access = try await visibleSleepWindow(in: window, store: store) else {
        return empty
      }
      let start = access.visible.start
      let previous = cursor?.timeZone == calendar.timeZone ? cursor : nil
      let anchor = MeasurementAnchor.resume(previous?.query, in: window, earliest: access.earliestAuthorized)
      let predicateStart = anchor?.start ?? start
      let result: HKAnchoredObjectQueryDescriptor<HKCategorySample>.Result
      do {
        result = try await sleepPage(start: predicateStart, anchor: anchor?.value, store: store)
      } catch let error as HKError where error.code == .errorInvalidArgument && anchor != nil {
        try Task.checkCancellation()
        let reset = try await sleepPage(start: start, anchor: nil, store: store)
        return try await reconcileSleep(reset, since: nil, in: recent, predicateStart: start)
      } catch let error as HKError where error.code == .errorNoData && anchor != nil {
        // Keep the anchor after a positive visibility probe, even when upgrading today's stored summary.
        let batches = try await updatedSleepBatches(
          for: recent.requiredWakeDays, in: history, calendar: calendar, through: history.end,
          retainingStagesFor: history.end
        )
        return SleepHistoryChanges(batches: batches, cursor: previous)
      }
      try Task.checkCancellation()
      if !refreshToday, let anchor, result.newAnchor == anchor.value,
         result.addedSamples.isEmpty, result.deletedObjects.isEmpty, previous?.query.window.start == window.start
      {
        return SleepHistoryChanges(batches: [], cursor: previous)
      }
      return try await reconcileSleep(
        result, since: anchor == nil ? nil : previous, in: recent, predicateStart: predicateStart
      )
    } catch where Task.isCancelled {
      throw CancellationError()
    } catch let error as HKError where error.code == .errorNoData {
      return empty
    } catch {
      throw Self.serviceError(for: error, fallback: .queryFailed)
    }
  }

  private func visibleSleepWindow(in window: DateInterval, store: HKHealthStore) async throws -> QueryWindow? {
    let type = HealthKitTypes.sleepAnalysis
    guard let access = try await queryWindow(for: type, in: window, store: store) else {
      return nil
    }
    let visible = HKQuery.predicateForSamples(withStart: access.visible.start, end: access.visible.end)
    let probe = HKSamplePredicate<HKCategorySample>.categorySample(type: type, predicate: visible)
    return try await hasVisibleSamples(matching: probe, store: store) ? access : nil
  }

  private func sleepPage(
    start: Date, anchor: HKQueryAnchor?, store: HKHealthStore
  ) async throws -> HKAnchoredObjectQueryDescriptor<HKCategorySample>.Result {
    try Task.checkCancellation()
    let predicate = HKQuery.predicateForSamples(withStart: start, end: nil)
    return try await HKAnchoredObjectQueryDescriptor(
      predicates: [.categorySample(type: HealthKitTypes.sleepAnalysis, predicate: predicate)], anchor: anchor
    ).result(for: store)
  }

  private func reconcileSleep(
    _ result: HKAnchoredObjectQueryDescriptor<HKCategorySample>.Result,
    since previous: SleepHistoryCursor?, in recent: RecentSleepWindow, predicateStart: Date
  ) async throws -> SleepHistoryChanges {
    try Task.checkCancellation()
    let history = recent.history
    let calendar = recent.calendar
    let window = recent.query
    let conversion = try SleepSampleQuery(in: window)
    var index = previous?.sampleDays.filter { $0.value >= window.start } ?? [:]
    var changed = recent.requiredWakeDays
    var samples: [SleepSample] = []
    var hasFuture = false
    for parent in result.addedSamples {
      guard parent.endDate <= history.end else {
        hasFuture = true
        continue
      }
      guard let sample = conversion.sample(from: parent) else {
        continue
      }
      let day = calendar.startOfDay(for: sample.interval.end)
      index[parent.uuid] = day
      changed.insert(day)
      if previous == nil {
        samples.append(sample)
      }
    }
    for deleted in result.deletedObjects {
      if let day = index.removeValue(forKey: deleted.uuid) {
        changed.insert(day)
      }
    }

    let next = try MeasurementAnchor(start: predicateStart, value: result.newAnchor).cursor(in: window)
    let cursor = hasFuture ? previous : SleepHistoryCursor(query: next, timeZone: calendar.timeZone, sampleDays: index)
    if previous == nil {
      let batch = MainSleepSession.batch(
        from: samples, in: window, wakeDays: history.start ... history.end, calendar: calendar,
        retainingStagesFor: history.end
      )
      return SleepHistoryChanges(batches: [batch], cursor: cursor)
    }

    let batches = try await updatedSleepBatches(
      for: changed, in: history, calendar: calendar, through: history.end, retainingStagesFor: history.end
    )
    return SleepHistoryChanges(batches: batches, cursor: cursor)
  }

  func updatedSleepBatches(
    for changed: Set<Date>, in history: DateInterval, calendar: Calendar, through visibleEnd: Date,
    retainingStagesFor currentDay: Date?
  ) async throws -> [SleepHistoryChanges.Batch] {
    try Task.checkCancellation()
    var batches: [SleepHistoryChanges.Batch] = []
    for days in try Self.affectedWakeDays(changed, in: history, calendar: calendar) {
      try Task.checkCancellation()
      let first = calendar.startOfDay(before: days.lowerBound)
      guard let afterLast = calendar.date(byAdding: .day, value: 2, to: days.upperBound) else {
        throw AppleHealthError.queryFailed
      }
      // Include both surrounding nights so a cross-midnight session is never cut at a day boundary.
      let interval = DateInterval(start: first, end: min(visibleEnd, afterLast))
      let visible = try await sleepSamples(in: interval)
      try Task.checkCancellation()
      batches.append(MainSleepSession.batch(
        from: visible, in: interval, wakeDays: days, calendar: calendar, retainingStagesFor: currentDay
      ))
    }
    return batches
  }

  /// A change can move the main session across midnight in either direction. Merge adjacent wake days.
  static func affectedWakeDays(
    _ changed: Set<Date>, in history: DateInterval, calendar: Calendar
  ) throws -> [ClosedRange<Date>] {
    let last = calendar.startOfDay(for: history.end)
    var ranges: [ClosedRange<Date>] = []
    for day in changed.sorted() {
      guard let next = calendar.dateInterval(of: .day, for: day)?.end else {
        throw AppleHealthError.queryFailed
      }
      let start = max(history.start, calendar.startOfDay(before: day))
      let end = min(last, next)
      guard start <= end else {
        continue
      }
      if let prior = ranges.last, calendar.startOfDay(before: start) <= prior.upperBound {
        ranges[ranges.count - 1] = prior.lowerBound ... max(end, prior.upperBound)
      } else {
        ranges.append(start ... end)
      }
    }
    return ranges
  }
}
