import AANModels
import Foundation
import SwiftData

struct SleepSummaryBatch: Sendable {
  private let first: String
  private let last: String
  private var summariesByDay: [String: SleepSummary] = [:]

  init(_ summaries: [SleepSummary], from firstWakeDay: Date, through lastWakeDay: Date, timeZone: TimeZone) throws {
    first = try SleepSummaryValidation.wakeDay(containing: firstWakeDay, timeZone: timeZone)
    last = try SleepSummaryValidation.wakeDay(containing: lastWakeDay, timeZone: timeZone)
    guard first <= last else {
      throw SleepSummaryStore.StoreError.invalidWakeDate
    }
    for summary in summaries {
      try SleepSummaryValidation.validate(summary)
      let day = try SleepSummaryValidation.wakeDay(containing: summary.endDate, timeZone: timeZone)
      guard (first ... last).contains(day), summariesByDay[day] == nil else {
        throw SleepSummaryStore.StoreError.invalidSummary
      }
      summariesByDay[day] = summary
    }
  }

  func apply(to context: ModelContext) throws {
    let rows = try context.fetch(SleepSummaryQuery.days(from: first, through: last))
    for row in rows where summariesByDay[row.wakeDay] == nil {
      context.delete(row)
    }
    for (day, summary) in summariesByDay {
      context.insert(HealthDataSchemaV1.Record(wakeDay: day, summary: summary))
    }
    try Task.checkCancellation()
  }
}
