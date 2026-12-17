@testable import AACUseCases
import AAJServices
@testable import AAMStorages
import AANModels
import Dependencies
import Foundation
import Testing

struct ReadTodaySleepTests {
  @Test func `card and detail read the same persisted session and reflect a deletion`() async throws {
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    defer { #expect(throws: Never.self) { try FileManager.default.removeItem(at: directory) } }
    let store = SleepSummaryStore(storage: .init(directory: directory))
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    let day = Date(timeIntervalSinceReferenceDate: 86400)
    let now = day.addingTimeInterval(7200)
    let stage = SleepSample(interval: DateInterval(start: day, duration: 3600), state: .core)
    let session = try #require(SleepSession(stages: [stage]))
    let batch = SleepHistoryChanges.Batch(
      wakeDays: day ... day, summaries: [session.summary], todaySession: session
    )
    try await store.apply(.init(batches: [batch], cursor: nil), timeZone: .gmt, today: now)
    try await withDependencies {
      $0.sleepSummaryRepository = SleepSummaryRepository(store: store)
    } operation: {
      let read = ReadTodaySleep()
      #expect(try await read(now: now, calendar: calendar) == session)
      let deletion = SleepHistoryChanges.Batch(wakeDays: day ... day, summaries: [])
      try await store.apply(.init(batches: [deletion], cursor: nil), timeZone: .gmt, today: now)
      #expect(try await read(now: now, calendar: calendar) == nil)
    }
  }

  @Test func `local chart reads report storage errors without accessing HealthKit`() async throws {
    let file = URL.temporaryDirectory.appending(path: UUID().uuidString)
    try Data().write(to: file)
    defer { #expect(throws: Never.self) { try FileManager.default.removeItem(at: file) } }

    await #expect(throws: CocoaError.self) {
      try await withDependencies {
        $0.sleepSummaryRepository = SleepSummaryRepository(store: SleepSummaryStore(storage: .init(directory: file)))
      } operation: {
        _ = try await ReadTodaySleep()(now: .now, calendar: .current)
      }
    }
  }
}
