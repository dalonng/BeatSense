import AANModels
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
