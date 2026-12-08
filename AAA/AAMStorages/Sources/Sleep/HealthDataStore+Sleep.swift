import AANModels
import Foundation

public extension HealthDataStore {
  /// Each stored summary represents a distinct local wake day.
  func sleepSummaryCount() async throws -> Int {
    try Task.checkCancellation()
    return try await open().sleepSummaryCount()
  }

  /// A later save for the same local wake date replaces the entire summary, including its stages.
  func save(_ summary: SleepSummary, timeZone: TimeZone = .current) async throws {
    try Self.validate(summary)
    let wakeDay = Self.wakeDay(containing: summary.endDate, timeZone: timeZone)
    try await open().save(summary, for: wakeDay)
  }

  /// Reconciles a complete set of visible wake days in one transaction, including days with no summary.
  func replaceSummaries(
    _ summaries: [SleepSummary],
    from firstWakeDay: Date,
    through lastWakeDay: Date,
    timeZone: TimeZone
  ) async throws {
    guard firstWakeDay.timeIntervalSinceReferenceDate.isFinite,
          lastWakeDay.timeIntervalSinceReferenceDate.isFinite
    else {
      throw StoreError.invalidWakeDate
    }
    let first = Self.wakeDay(containing: firstWakeDay, timeZone: timeZone)
    let last = Self.wakeDay(containing: lastWakeDay, timeZone: timeZone)
    guard first <= last else {
      throw StoreError.invalidWakeDate
    }
    var summariesByDay: [String: SleepSummary] = [:]
    for summary in summaries {
      try Self.validate(summary)
      let day = Self.wakeDay(containing: summary.endDate, timeZone: timeZone)
      guard (first ... last).contains(day), summariesByDay[day] == nil else {
        throw StoreError.invalidSummary
      }
      summariesByDay[day] = summary
    }
    try Task.checkCancellation()
    try await open().replaceSummaries(summariesByDay, from: first, through: last)
  }

  func summary(forWakeDayContaining date: Date, timeZone: TimeZone = .current) async throws -> SleepSummary? {
    guard date.timeIntervalSinceReferenceDate.isFinite else {
      throw StoreError.invalidWakeDate
    }
    let wakeDay = Self.wakeDay(containing: date, timeZone: timeZone)
    return try await open().summary(for: wakeDay)
  }
}

private extension HealthDataStore {
  static func wakeDay(containing date: Date, timeZone: TimeZone) -> String {
    date.formatted(Date.ISO8601FormatStyle(timeZone: timeZone).year().month().day())
  }

  static func validate(_ summary: SleepSummary) throws {
    let elapsed = summary.endDate.timeIntervalSince(summary.startDate)
    let stages = summary.stageDurations.values
    guard elapsed.isFinite, elapsed > 0,
          stages.allSatisfy({ $0.isFinite && $0 >= 0 })
    else {
      throw StoreError.invalidSummary
    }
    // Stage intervals are disjoint. Allow rounding from adding their fractional seconds.
    let observed = stages.reduce(0, +)
    guard observed - elapsed <= elapsed.ulp * Double(stages.count) else {
      throw StoreError.invalidSummary
    }
  }
}
