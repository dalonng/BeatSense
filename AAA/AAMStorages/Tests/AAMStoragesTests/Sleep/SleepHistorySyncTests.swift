@testable import AAMStorages
import AANModels
import Foundation
import Testing

struct SleepHistorySyncTests {
  private let directory = TemporaryStoreDirectory()

  @Test func `preview uses prior committed wake days and excludes awake time and the extra query day`() async throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "America/Los_Angeles"))
    let extra = try Date("2026-10-31T07:00:00Z", strategy: .iso8601)
    let first = try Date("2026-11-01T07:00:00Z", strategy: .iso8601)
    let last = try Date("2026-11-03T08:00:00Z", strategy: .iso8601)
    let cutoff = last + 8 * 3600
    let cursor = SleepHistoryCursor(
      query: .init(anchor: Data([1]), predicateStart: extra, window: .init(start: extra, end: cutoff)),
      timeZone: calendar.timeZone, sampleDays: [:]
    )
    let overnight = SleepSummary(
      startDate: first - 3600, endDate: first + 8 * 3600,
      stageDurations: [.core: 7200, .deep: 1200, .rem: 1800, .awake: 600]
    )
    let latest = SleepSummary(startDate: cutoff - 3600, endDate: cutoff, stageDurations: [.asleep: 3600])
    let batch = SleepHistoryChanges.Batch(wakeDays: first ... last, summaries: [latest, overnight])
    do {
      let store = SleepSummaryStore(storage: .init(directory: directory.url))
      try await store.save(
        .init(startDate: extra, endDate: extra + 3600, stageDurations: [.core: 3600]), timeZone: calendar.timeZone
      )
      try await store.apply(.init(batches: [batch], cursor: cursor), timeZone: calendar.timeZone)
    }
    let store = SleepSummaryStore(storage: .init(directory: directory.url))
    let window = DateInterval(start: extra, end: cutoff + 86400)
    let preview = try await store.previewDurations(in: window, calendar: calendar)
    #expect(preview == [.init(day: first, value: 10200), .init(day: last, value: 3600)])
    let recent = DateInterval(start: last, end: window.end)
    #expect(try await store.previewDurations(in: recent, calendar: calendar) == [.init(day: last, value: 3600)])
    #expect(try await store.cursor() == cursor)
  }

  @Test func `preview requires an overlapping recent cursor and respects the exact cutoff and zone`() async throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    let day = try Date("2026-03-08T00:00:00Z", strategy: .iso8601)
    let cutoff = day + 3600
    let history = DateInterval(start: day - 86400, end: cutoff)
    let cursor = SleepHistoryCursor(
      query: .init(anchor: Data([1]), predicateStart: history.start, window: history),
      timeZone: .gmt, sampleDays: [:]
    )
    let store = SleepSummaryStore(storage: .init(directory: directory.url))
    let window = DateInterval(start: day, end: day + 86400)
    let change = SleepHistoryChanges(batches: [], cursor: cursor)
    try await store.apply(change, timeZone: .gmt, scope: .older)
    #expect(try await store.previewDurations(in: window, calendar: calendar) == nil)
    try await store.apply(change, timeZone: .gmt)
    try await store.save(
      .init(startDate: day, endDate: cutoff + 1, stageDurations: [.core: 1800]), timeZone: .gmt
    )
    #expect(try await store.previewDurations(in: window, calendar: calendar) == [])
    let past = DateInterval(start: day, end: cutoff - 1)
    #expect(try await store.previewDurations(in: past, calendar: calendar) == nil)
    let future = DateInterval(start: window.end, duration: 86400)
    #expect(try await store.previewDurations(in: future, calendar: calendar) == nil)
    calendar.timeZone = try #require(TimeZone(identifier: "Europe/London"))
    #expect(try await store.previewDurations(in: window, calendar: calendar) == nil)
  }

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
