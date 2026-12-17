import AAJServices
import AANModels
import Dependencies
import Foundation

/// Only the verified local session is used by Today and its stage chart.
struct ReadTodaySleep: Sendable {
  @Dependency(\.sleepSummaryRepository) private var repository

  func callAsFunction(now: Date, calendar: Calendar) async throws -> SleepSession? {
    #if AABDEVELOP
      let start = ContinuousClock.now
      defer { TodayLoadTrace.current?.record(.sleep, .sleep, start.duration(to: .now)) }
    #endif
    return try await repository.today(now: now, calendar: calendar)
  }
}
