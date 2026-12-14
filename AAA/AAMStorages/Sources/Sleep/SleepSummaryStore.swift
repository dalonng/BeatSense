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

  /// Individual saves complete even when the caller is cancelled.
  public func save(_ summary: SleepSummary, timeZone: TimeZone = .current) async throws {
    try SleepSummaryValidation.validate(summary)
    let day = try SleepSummaryValidation.wakeDay(containing: summary.endDate, timeZone: timeZone)
    try await storage.open().commit { context in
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
      try batch.apply(to: context)
    }
  }
}
