import AAJServices
import Dependencies
import Foundation

struct SynchronizeSleepHistory: Sendable {
  enum Failure: Error {
    case needsAuthorization
  }

  @Dependency(\.healthAuthorizationRepository) private var authorization
  @Dependency(\.sleepSummaryRepository) private var repository

  func callAsFunction(now: Date, calendar: Calendar, requestAuthorization: Bool) async throws -> SleepSummaryRepository
    .RecentSleep
  {
    try await prepare(requestAuthorization: requestAuthorization)
    #if AABDEVELOP
      let start = ContinuousClock.now
      defer { TodayLoadTrace.current?.record(.sleep, .sleepSync, start.duration(to: .now)) }
    #endif
    let timing = try await repository.synchronizeHistory(now: now, calendar: calendar)
    #if AABDEVELOP
      let trace = TodayLoadTrace.current
      trace?.record(.sleep, .cursor, timing.cursor)
      trace?.record(.sleep, .healthKit, timing.healthKit)
      trace?.record(.sleep, .commit, timing.commit)
    #endif
    return timing.recentSleep
  }

  private func prepare(requestAuthorization: Bool) async throws {
    try Task.checkCancellation()
    #if AABDEVELOP
      let start = ContinuousClock.now
      defer { TodayLoadTrace.current?.record(.sleep, .sleepAuthorization, start.duration(to: .now)) }
    #endif
    if requestAuthorization {
      try await authorization.requestReadAuthorization(for: .sleep)
    }
    if try await authorization.needsAuthorizationRequest(for: .sleep) {
      throw Failure.needsAuthorization
    }
  }
}
