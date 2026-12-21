@testable import AAJServices
import AAKHealthKit
@testable import AAMStorages
import AANModels
import Foundation
import Testing

struct SleepSummaryRepositoryTests {
  @Test func `a cold start rebuilds sleep coverage once and invalidates HRV only when intervals change`() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
    let now = try Date("2026-11-02T18:00:00Z", strategy: .iso8601)
    let first = try #require(HealthHistory.trendStart(at: now, calendar: calendar))
    let window = DateInterval(start: first, end: now)
    var sleep = SleepSummaryRepository.RecentSleep()
    let required = sleep.requiredDays(in: window, calendar: calendar)
    #expect(required.count == 30)
    #expect(required.min() == first)
    #expect(required.max() == calendar.startOfDay(for: now))
    let night = DateInterval(start: first.addingTimeInterval(-3600), duration: 7200)
    let session = try #require(SleepSession(stages: [.init(interval: night, state: .core)]))
    let batch = SleepHistoryChanges.Batch(
      wakeDays: first ... first, summaries: [session.summary], asleepByWakeDay: [first: session.asleepIntervals]
    )
    sleep.reconcile([batch], in: window, calendar: calendar)
    let original = sleep.revision
    #expect(sleep.asleepByWakeDay == [first: [night]])
    #expect(sleep.requiredDays(in: window, calendar: calendar).isEmpty)
    sleep.reconcile([], in: window, calendar: calendar)
    sleep.reconcile([batch], in: window, calendar: calendar)
    #expect(sleep.revision == original)
    let shifted = DateInterval(start: night.start.addingTimeInterval(60), duration: 7200)
    let revised = try #require(SleepSession(stages: [.init(interval: shifted, state: .core)]))
    let correction = SleepHistoryChanges.Batch(
      wakeDays: first ... first, summaries: [revised.summary], asleepByWakeDay: [first: revised.asleepIntervals]
    )
    sleep.reconcile([correction], in: window, calendar: calendar)
    #expect(sleep.revision != original)
    #expect(sleep.asleepByWakeDay == [first: [shifted]])
    let corrected = sleep.revision
    sleep.reconcile([.init(wakeDays: first ... first, summaries: [])], in: window, calendar: calendar)
    #expect(sleep.asleepByWakeDay.isEmpty)
    #expect(sleep.revision != corrected)
    sleep.reconcile([batch], in: window, calendar: calendar)
    let tomorrow = try #require(calendar.date(byAdding: .day, value: 1, to: now))
    let next = try DateInterval(
      start: #require(HealthHistory.trendStart(at: tomorrow, calendar: calendar)),
      end: tomorrow
    )
    sleep.reconcile([], in: next, calendar: calendar)
    #expect(sleep.asleepByWakeDay.isEmpty)
    #expect(!sleep.requiredDays(in: window, calendar: calendar).isEmpty)
    calendar.timeZone = .gmt
    #expect(!sleep.requiredDays(in: next, calendar: calendar).isEmpty)
  }

  @Test func `synchronizing sleep propagates a failure to open storage`() async throws {
    let file = URL.temporaryDirectory.appending(path: UUID().uuidString)
    try Data().write(to: file)
    defer { #expect(throws: Never.self) { try FileManager.default.removeItem(at: file) } }
    let repository = SleepSummaryRepository(store: SleepSummaryStore(storage: .init(directory: file)))
    await #expect(throws: CocoaError.self) {
      try await repository.synchronizeHistory()
    }
  }

  @Test func `cancelled startup and Today reads propagate cancellation before opening the store`() async {
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
    let repository = SleepSummaryRepository(store: SleepSummaryStore(storage: .init(directory: directory)))
    await withTaskGroup(of: Void.self) { group in
      group.cancelAll()
      group.addTask {
        await #expect(throws: CancellationError.self) {
          try await repository.synchronizeHistory()
        }
        await #expect(throws: CancellationError.self) {
          try await repository.today()
        }
      }
    }
    #expect(!FileManager.default.fileExists(atPath: directory.path()))
  }

  @Test func `invalid dates cannot start a history query or change local summaries`() async {
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
    let repository = SleepSummaryRepository(store: SleepSummaryStore(storage: .init(directory: directory)))
    let invalidDate = Date(timeIntervalSinceReferenceDate: .infinity)
    await #expect(throws: AppleHealthError.queryFailed) {
      try await repository.synchronizeHistory(now: invalidDate)
    }
    await #expect(throws: AppleHealthError.queryFailed) {
      try await repository.today(now: invalidDate)
    }
    #expect(!FileManager.default.fileExists(atPath: directory.path()))
  }
}
