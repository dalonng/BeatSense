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
    let trace = TodayLoadTrace.current
    let interval = trace?.start(.sleep, .sleepSync)
    defer { interval?.finish() }
    let timing = try await repository.synchronizeHistory(now: now, calendar: calendar)
    trace?.record(.sleep, .cursor, timing.cursor)
    trace?.record(.sleep, .healthKit, timing.healthKit)
    trace?.record(.sleep, .commit, timing.commit)
    return timing.recentSleep
  }

  private func prepare(requestAuthorization: Bool) async throws {
    try Task.checkCancellation()
    let interval = TodayLoadTrace.current?.start(.sleep, .sleepAuthorization)
    defer { interval?.finish() }
    if requestAuthorization {
      try await authorization.requestReadAuthorization(for: .sleep)
    }
    if try await authorization.needsAuthorizationRequest(for: .sleep) {
      throw Failure.needsAuthorization
    }
  }
}
