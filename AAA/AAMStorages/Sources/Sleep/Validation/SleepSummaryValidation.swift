import AANModels
import Foundation

enum SleepSummaryValidation {
  static func wakeDay(containing date: Date, timeZone: TimeZone) throws -> String {
    guard date.timeIntervalSinceReferenceDate.isFinite else {
      throw SleepSummaryStore.StoreError.invalidWakeDate
    }
    return date.formatted(Date.ISO8601FormatStyle(timeZone: timeZone).year().month().day())
  }

  static func validate(_ summary: SleepSummary) throws {
    let elapsed = summary.endDate.timeIntervalSince(summary.startDate)
    let stages = summary.stageDurations.values
    guard elapsed.isFinite, elapsed > 0,
          stages.allSatisfy({ $0.isFinite && $0 >= 0 })
    else {
      throw SleepSummaryStore.StoreError.invalidSummary
    }
    // Stage intervals are disjoint. Allow rounding from adding their fractional seconds.
    let observed = stages.reduce(0, +)
    guard observed - elapsed <= elapsed.ulp * Double(stages.count) else {
      throw SleepSummaryStore.StoreError.invalidSummary
    }
  }
}
