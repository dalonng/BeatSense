import AAJServices
import AANModels
import Dependencies
import Foundation

/// Only the verified local session is used by Today and its stage chart.
struct ReadTodaySleep: Sendable {
  @Dependency(\.sleepSummaryRepository) private var repository

  func callAsFunction(now: Date, calendar: Calendar) async throws -> SleepSession? {
    let interval = TodayLoadTrace.current?.start(.sleep, .sleep)
    defer { interval?.finish() }
    return try await repository.today(now: now, calendar: calendar)
  }
}
