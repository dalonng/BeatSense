import AAJServices
import Dependencies
import Foundation

struct SynchronizeSleepHistory: Sendable {
  @Dependency(\.sleepSummaryRepository) private var repository

  func callAsFunction(now: Date, calendar: Calendar) async throws -> SleepSummaryRepository.RecentSleep {
    try Task.checkCancellation()
    let trace = TodayLoadTrace.current
    let interval = trace?.start(.sleep, .sleepSync)
    defer { interval?.finish() }
    let timing = try await repository.synchronizeHistory(now: now, calendar: calendar)
    trace?.record(.sleep, .cursor, timing.cursor)
    trace?.record(.sleep, .healthKit, timing.healthKit)
    trace?.record(.sleep, .commit, timing.commit)
    return timing.recentSleep
  }
}
