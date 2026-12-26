import AANModels
import AARFoundation
import Foundation
import SwiftData

public struct SleepSummaryStore: Sendable {
  public static let shared = SleepSummaryStore(storage: .shared)

  public enum StoreError: Error, Equatable {
    case invalidSummary
    case invalidWakeDate
  }

  let storage: HealthDataStore

  /// Each stored summary represents a distinct local wake day.
  public func count() async throws -> Int {
    try Task.checkCancellation()
    return try await storage.open().read { context in
      try context.fetchCount(FetchDescriptor<HealthDataSchemaV1.Record>())
    }
  }

  public func summary(forWakeDayContaining date: Date, timeZone: TimeZone = .current) async throws -> SleepSummary? {
    let day = try SleepSummaryValidation.wakeDay(containing: date, timeZone: timeZone)
    return try await storage.open().read { context in
      try context.fetch(SleepSummaryQuery.day(day)).first?.summary
    }
  }

  /// Returns committed seconds asleep by local wake day. A missing or incompatible cursor has no preview.
  public func previewDurations(in interval: DateInterval, calendar: Calendar) async throws -> [DailyHealthValue]? {
    try Task.checkCancellation()
    guard interval.hasFiniteBounds, interval.duration > 0 else {
      return nil
    }
    return try await storage.open().read { context in
      try Task.checkCancellation()
      guard let window = try SleepSummaryQuery.previewWindow(in: interval, calendar: calendar, context: context) else {
        return nil
      }
      let zone = calendar.timeZone
      let first = try SleepSummaryValidation.wakeDay(containing: window.lowerBound, timeZone: zone)
      let last = try SleepSummaryValidation.wakeDay(containing: window.upperBound, timeZone: zone)
      let rows = try context.fetch(SleepSummaryQuery.days(from: first, through: last))
      return try rows.compactMap { row -> DailyHealthValue? in
        try Task.checkCancellation()
        guard window.contains(row.endDate),
              try SleepSummaryValidation.wakeDay(containing: row.endDate, timeZone: zone) == row.wakeDay
        else {
          return nil
        }
        let summary = row.summary
        try SleepSummaryValidation.validate(summary)
        let seconds = summary.asleepDuration
        guard seconds > 0 else {
          return nil
        }
        return DailyHealthValue(day: calendar.startOfDay(for: summary.endDate), value: seconds)
      }.sorted { $0.day < $1.day }
    }
  }

  public func session(forWakeDayContaining date: Date, timeZone: TimeZone = .current) async throws -> SleepSession? {
    try await storedSleep(on: date, timeZone: timeZone).session
  }

  /// A V6 store can already have today's summary and a current anchor, but no matching stage intervals.
  public func needsSession(forWakeDayContaining date: Date, timeZone: TimeZone) async throws -> Bool {
    do {
      let stored = try await storedSleep(on: date, timeZone: timeZone)
      return stored.hasSummary && stored.session == nil
    } catch is DecodingError {
      // A damaged payload also needs a fresh reading of this wake day.
      return true
    } catch StoreError.invalidSummary {
      return true
    }
  }

  private func storedSleep(
    on date: Date,
    timeZone: TimeZone
  ) async throws -> (hasSummary: Bool, session: SleepSession?) {
    try Task.checkCancellation()
    let day = try SleepSummaryValidation.wakeDay(containing: date, timeZone: timeZone)
    return try await storage.open().read { context in
      guard let summary = try context.fetch(SleepSummaryQuery.day(day)).first?.summary else {
        return (false, nil)
      }
      return try (true, TodaySleepPersistence.read(day: day, timeZone: timeZone, summary: summary, in: context))
    }
  }

  /// Individual saves complete even when the caller is cancelled.
  public func save(_ summary: SleepSummary, timeZone: TimeZone = .current) async throws {
    try SleepSummaryValidation.validate(summary)
    let day = try SleepSummaryValidation.wakeDay(containing: summary.endDate, timeZone: timeZone)
    try await storage.open().commit { context in
      try TodaySleepPersistence.discard(in: context) { $0 == day }
      context.insert(HealthDataSchemaV1.Record(wakeDay: day, summary: summary))
    }
  }

  /// Reconcile all wake days in the inclusive range, including days with no visible sleep.
  public func replace(
    _ summaries: [SleepSummary], from firstWakeDay: Date, through lastWakeDay: Date, timeZone: TimeZone
  ) async throws {
    let batch = try SleepSummaryBatch(summaries, from: firstWakeDay, through: lastWakeDay, timeZone: timeZone)
    try Task.checkCancellation()
    try await storage.open().commit { context in
      try TodaySleepPersistence.discard(in: context, ifAffected: batch.contains)
      try batch.apply(to: context)
    }
  }
}
