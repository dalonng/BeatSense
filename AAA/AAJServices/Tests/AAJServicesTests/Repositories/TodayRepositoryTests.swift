@testable import AAJServices
@testable import AAMStorages
import AANModels
import Dependencies
import Foundation
import Testing

final class TodayRepositoryTests: Sendable {
  private let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)

  deinit {
    do {
      try FileManager.default.removeItem(at: directory)
    } catch let error as CocoaError where error.code == .fileNoSuchFile || error.code == .fileReadNoSuchFile {
      // Empty and failed HealthKit queries never open the database.
    } catch {
      Issue.record(error)
    }
  }

  @Test func `the injected repository saves the summary under its local wake day before returning`() async throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(secondsFromGMT: 14 * 3600))
    let wake = try Date("2026-12-08T18:00:00Z", strategy: .iso8601) // December 9 at 08:00 locally.
    let interval = DateInterval(start: wake.addingTimeInterval(-8 * 3600), end: wake)
    let expected = SleepSummary(startDate: interval.start, endDate: wake, stageDurations: [.deep: interval.duration])

    let injected = makeRepository { _ in [SleepSample(interval: interval, state: .deep)] }
    let result = try await withDependencies {
      $0.todayRepository = injected
    } operation: {
      @Dependency(\.todayRepository) var repository
      return try await repository.sleepSummary(now: wake, calendar: calendar)
    }

    #expect(result == expected)
    let reopened = SleepSummaryStore(directory: directory)
    #expect(try await reopened.summary(forWakeDayContaining: wake, timeZone: calendar.timeZone) == expected)
    #expect(try await reopened.summary(forWakeDayContaining: wake, timeZone: .gmt) == nil)
  }

  @Test func `no visible sleep returns nil without saving`() async throws {
    let repository = makeRepository { _ in [] }
    #expect(try await repository.sleepSummary() == nil)
    #expect(!FileManager.default.fileExists(atPath: directory.path()))
  }

  @Test func `a failed HealthKit query propagates without saving`() async {
    let repository = makeRepository { _ in throw AppleHealthError.queryFailed }
    await #expect(throws: AppleHealthError.queryFailed) {
      try await repository.sleepSummary()
    }
    #expect(!FileManager.default.fileExists(atPath: directory.path()))
  }

  @Test func `a failed save propagates to the caller`() async throws {
    let wake = Date(timeIntervalSinceReferenceDate: 3600)
    let sample = SleepSample(interval: DateInterval(start: wake.addingTimeInterval(-3600), end: wake), state: .core)
    try Data().write(to: directory) // A regular file prevents creation of the database directory.
    let repository = makeRepository { _ in [sample] }
    await #expect(throws: CocoaError.self) {
      try await repository.sleepSummary(now: wake)
    }
  }

  @Test func `a second refresh reads and saves after the pending wake day summary is committed`() async throws {
    let wake = Date(timeIntervalSinceReferenceDate: 3600)
    let interval = DateInterval(start: wake.addingTimeInterval(-3600), end: wake)
    let original = SleepSummary(startDate: interval.start, endDate: wake, stageDurations: [.core: interval.duration])
    let revised = SleepSummary(startDate: interval.start, endDate: wake, stageDurations: [.deep: interval.duration])
    let started = AsyncStream<Void>.makeStream()
    let release = AsyncStream<Void>.makeStream()
    let store = SleepSummaryStore(directory: directory)
    let repository = makeRepository { window in
      if window.end == wake {
        started.continuation.finish()
        for await _ in release.stream {}
        return [SleepSample(interval: interval, state: .core)]
      }
      let committed = try await store.summary(forWakeDayContaining: wake)
      #expect(committed == original)
      return [SleepSample(interval: interval, state: .deep)]
    }

    async let first = repository.sleepSummary(now: wake)
    for await _ in started.stream {}
    let second = await startRefresh(on: repository, now: wake.addingTimeInterval(1))
    release.continuation.finish()
    let results = try await (first, second.value)
    #expect(results.0 == original)
    #expect(results.1 == revised)
    #expect(try await SleepSummaryStore(directory: directory).summary(forWakeDayContaining: wake) == revised)
  }

  /// Starting on the repository actor lets the second call enter before the first query is released.
  private func startRefresh(on repository: isolated TodayRepository, now: Date) -> Task<SleepSummary?, any Error> {
    Task.immediate { try await repository.sleepSummary(now: now) }
  }

  private func makeRepository(readSleep: @escaping @Sendable (DateInterval) async throws -> [SleepSample])
    -> TodayRepository
  {
    TodayRepository(
      appleHealth: AppleHealthClient(
        readHeartRate: unimplemented("readHeartRate"),
        checkAuthorization: unimplemented("checkAuthorization"),
        requestAuthorization: unimplemented("requestAuthorization"),
        observeChanges: { _ in Issue.record("Unexpected observation during sleep query") },
        readSleep: readSleep,
        readChanges: unimplemented("readChanges"),
        readAuthorizationDates: unimplemented("readAuthorizationDates")
      ),
      sleepStore: SleepSummaryStore(directory: directory)
    )
  }
}
