@testable import AAMStorages
import AANModels
import Foundation
import Testing

struct SleepHistorySyncTests {
  private let directory = TemporaryStoreDirectory()

  @Test func `the two sleep cursors survive separate updates and reject overlapping wake days`() async throws {
    let cutoff = try Date("2026-01-01T00:00:00Z", strategy: .iso8601)
    let day = cutoff.addingTimeInterval(-365 * 86400)
    let window = DateInterval(start: day.addingTimeInterval(-86400), end: cutoff)
    let older = SleepHistoryCursor(
      query: .init(anchor: Data([1]), predicateStart: window.start, window: window), timeZone: .gmt,
      sampleDays: [UUID(): day]
    )
    let recent = SleepHistoryCursor(
      query: .init(anchor: Data([2]), predicateStart: cutoff, window: .init(start: cutoff, duration: 86400)),
      timeZone: .gmt, sampleDays: [:]
    )
    let summary = SleepSummary(startDate: day.addingTimeInterval(-3600), endDate: day, stageDurations: [.core: 3600])
    let batch = SleepHistoryChanges.Batch(wakeDays: day ... day, summaries: [summary])
    do {
      let store = SleepSummaryStore(storage: .init(directory: directory.url))
      try await store.apply(.init(batches: [], cursor: recent), timeZone: .gmt)
      try await store.apply(.init(batches: [batch], cursor: older), timeZone: .gmt, scope: .older)
    }
    let store = SleepSummaryStore(storage: .init(directory: directory.url))
    #expect(try await store.cursor() == recent)
    #expect(try await store.cursor(scope: .older) == older)
    let crossed = SleepHistoryChanges.Batch(wakeDays: day ... cutoff, summaries: [])
    await #expect(throws: SleepSummaryStore.StoreError.invalidWakeDate) {
      try await store.apply(.init(batches: [crossed], cursor: older), timeZone: .gmt, scope: .older)
    }
    try await store.apply(.init(batches: [], cursor: nil), timeZone: .gmt)
    #expect(try await store.cursor() == nil)
    #expect(try await store.cursor(scope: .older) == older)
    #expect(try await store.summary(forWakeDayContaining: day, timeZone: .gmt) == summary)
  }

  @Test func `sparse sleep history persists its cursor and rolls back a failed correction`() async throws {
    let today = try Date("2026-12-14T00:00:00Z", strategy: .iso8601)
    let first = today.addingTimeInterval(-89 * 86400)
    let window = DateInterval(start: first.addingTimeInterval(-86400), end: today.addingTimeInterval(3600))
    let id = UUID()
    let summary = SleepSummary(
      startDate: first.addingTimeInterval(-3600), endDate: first, stageDurations: [.core: 3600]
    )
    let cursor = SleepHistoryCursor(
      query: .init(anchor: Data([1]), predicateStart: window.start, window: window), timeZone: .gmt,
      sampleDays: [id: first]
    )
    let initial = SleepHistoryChanges(batches: [.init(wakeDays: first ... today, summaries: [summary])], cursor: cursor)
    try await SleepSummaryStore(storage: .init(directory: directory.url)).apply(initial, timeZone: .gmt)
    let store = SleepSummaryStore(storage: .init(directory: directory.url))
    #expect(try await store.cursor() == cursor)
    #expect(try await store.count() == 1)
    let deletion = SleepHistoryChanges.Batch(wakeDays: first ... first, summaries: [])
    let invalid = SleepHistoryCursor(
      query: .init(anchor: Data(), predicateStart: window.start, window: window), timeZone: .gmt, sampleDays: [:]
    )
    await #expect(throws: SleepSummaryStore.StoreError.invalidWakeDate) {
      try await store.apply(.init(batches: [deletion], cursor: invalid), timeZone: .gmt)
    }
    #expect(try await store.cursor() == cursor)
    #expect(try await store.count() == 1)
    let next = SleepHistoryCursor(
      query: .init(anchor: Data([2]), predicateStart: window.start, window: window), timeZone: .gmt, sampleDays: [:]
    )
    try await store.apply(.init(batches: [deletion], cursor: next), timeZone: .gmt)
    #expect(try await store.count() == 0)
    #expect(try await store.cursor() == next)
  }
}
