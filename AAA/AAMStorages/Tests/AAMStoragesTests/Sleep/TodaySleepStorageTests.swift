@testable import AAMStorages
import AANModels
import Foundation
import SwiftData
import Testing

struct TodaySleepStorageTests {
  private let directory = TemporaryStoreDirectory()
  private let midnight = Date(timeIntervalSinceReferenceDate: 86400)

  @Test func `storage summary keeps the two sleep anchors distinct from summaries and stages`() async throws {
    let store = SleepSummaryStore(storage: .init(directory: directory.url))
    let current = try session()
    let wake = current.summary.endDate
    let recent = cursor(anchor: Data([1]))
    try await store.apply(changes(current, cursor: recent), timeZone: .gmt, today: wake)
    let initial = try await store.storageSummary()
    #expect(initial.records.hasRecentAnchor)
    #expect(!initial.records.hasOlderAnchor)
    #expect(initial.hasStages)

    let day = midnight.addingTimeInterval(-86400)
    let prior = SleepSummary(startDate: day.addingTimeInterval(-3600), endDate: day, stageDurations: [.core: 3600])
    let older = cursor(anchor: Data([2]), end: midnight)
    let batch = SleepHistoryChanges.Batch(wakeDays: day ... day, summaries: [prior])
    try await store.apply(.init(batches: [batch], cursor: older), timeZone: .gmt, scope: .older)
    let history = try await store.storageSummary()
    #expect(history.records.count == 2)
    #expect(history.records.earliest == day)
    #expect(history.records.latest == wake)
    #expect(history.records.hasOlderAnchor)
    #expect(history.hasStages)

    try await store.apply(changes(nil, cursor: recent), timeZone: .gmt, today: wake)
    let remaining = try await store.storageSummary()
    #expect(remaining.records.count == 1)
    #expect(remaining.records.latest == day)
    #expect(!remaining.hasStages)
  }

  @Test func `resolved stages survive reopening and unrelated or older changes`() async throws {
    let initial = try session()
    let recent = cursor(anchor: Data([1]))
    do {
      let store = SleepSummaryStore(storage: .init(directory: directory.url))
      try await store.apply(changes(initial, cursor: recent), timeZone: .gmt, today: initial.summary.endDate)
    }
    let store = SleepSummaryStore(storage: .init(directory: directory.url))
    let wake = initial.summary.endDate
    #expect(try await store.session(forWakeDayContaining: wake, timeZone: .gmt) == initial)
    #expect(try await !store.needsSession(forWakeDayContaining: wake, timeZone: .gmt))
    #expect(try await store.cursor() == recent)

    let previous = midnight.addingTimeInterval(-86400)
    let older = cursor(anchor: Data([2]), end: midnight)
    let otherDay = SleepHistoryChanges.Batch(wakeDays: previous ... previous, summaries: [])
    try await store.apply(.init(batches: [otherDay], cursor: older), timeZone: .gmt, scope: .older)
    try await store.apply(.init(batches: [otherDay], cursor: recent), timeZone: .gmt, today: wake)
    #expect(try await store.session(forWakeDayContaining: wake, timeZone: .gmt) == initial)

    let corrected = try session(first: .asleep)
    try await store.apply(changes(corrected, cursor: recent), timeZone: .gmt, today: wake)
    #expect(try await store.session(forWakeDayContaining: wake, timeZone: .gmt) == corrected)
    #expect(try await store.summary(forWakeDayContaining: wake, timeZone: .gmt) == corrected.summary)
    #expect(try await store.count() == 1)
  }

  @Test func `deleting stages summary and cursor respects rollback and cancellation`() async throws {
    let store = SleepSummaryStore(storage: .init(directory: directory.url))
    let initial = try session()
    let wake = initial.summary.endDate
    let recent = cursor(anchor: Data([1]))
    let next = cursor(anchor: Data([2]))
    try await store.apply(changes(initial, cursor: recent), timeZone: .gmt, today: wake)

    let invalid = changes(nil, cursor: cursor(anchor: Data()))
    await #expect(throws: SleepSummaryStore.StoreError.invalidWakeDate) {
      try await store.apply(invalid, timeZone: .gmt, today: wake)
    }
    let deletion = changes(nil, cursor: next)
    await withTaskGroup(of: Void.self) { group in
      group.cancelAll()
      group.addTask {
        await #expect(throws: CancellationError.self) {
          try await store.apply(deletion, timeZone: .gmt, today: wake)
        }
      }
    }
    #expect(try await store.cursor() == recent)
    #expect(try await store.session(forWakeDayContaining: wake, timeZone: .gmt) == initial)

    try await store.apply(deletion, timeZone: .gmt, today: wake)
    #expect(try await store.session(forWakeDayContaining: wake, timeZone: .gmt) == nil)
    #expect(try await !store.needsSession(forWakeDayContaining: wake, timeZone: .gmt))
    #expect(try await store.count() == 0)
    #expect(try await store.cursor() == next)
    let payloadCount = try await store.storage.open().read { context in
      try context.fetchCount(FetchDescriptor<HealthDataSchemaV7.TodaySleep>())
    }
    #expect(payloadCount == 0)
  }

  @Test func `day and zone changes retire stages even with no new samples`() async throws {
    let store = SleepSummaryStore(storage: .init(directory: directory.url))
    let initial = try session()
    let wake = initial.summary.endDate
    let recent = cursor(anchor: Data([1]))
    let zone = try #require(TimeZone(identifier: "Asia/Tokyo"))
    try await store.apply(changes(initial, cursor: recent), timeZone: .gmt, today: wake)
    #expect(try await store.session(forWakeDayContaining: wake, timeZone: zone) == nil)
    #expect(try await store.needsSession(forWakeDayContaining: wake, timeZone: zone))
    try await store.apply(.init(batches: [], cursor: nil), timeZone: zone, today: wake)
    #expect(try await store.session(forWakeDayContaining: wake, timeZone: .gmt) == nil)

    try await store.apply(changes(initial, cursor: recent), timeZone: .gmt, today: wake)
    let tomorrow = wake.addingTimeInterval(86400)
    try await store.apply(.init(batches: [], cursor: recent), timeZone: .gmt, today: tomorrow)
    #expect(try await store.session(forWakeDayContaining: wake, timeZone: .gmt) == nil)
    #expect(try await !store.needsSession(forWakeDayContaining: tomorrow, timeZone: .gmt))
    #expect(try await store.summary(forWakeDayContaining: wake, timeZone: .gmt) == initial.summary)
  }

  @Test func `a session must match the persisted wake day and summary`() async throws {
    let store = SleepSummaryStore(storage: .init(directory: directory.url))
    let initial = try session()
    let wake = initial.summary.endDate
    let revised = try session(first: .asleep)
    let recent = cursor(anchor: Data([1]))
    try await store.apply(changes(initial, cursor: recent), timeZone: .gmt, today: wake)
    let batch = SleepHistoryChanges.Batch(
      wakeDays: midnight ... midnight, summaries: [initial.summary], todaySession: revised
    )
    await #expect(throws: SleepSummaryStore.StoreError.invalidSummary) {
      try await store.apply(.init(batches: [batch], cursor: recent), timeZone: .gmt, today: wake)
    }
    #expect(try await store.session(forWakeDayContaining: wake, timeZone: .gmt) == initial)

    try await store.save(revised.summary, timeZone: .gmt)
    try await store.save(initial.summary, timeZone: .gmt)
    #expect(try await store.session(forWakeDayContaining: wake, timeZone: .gmt) == nil)
    #expect(try await store.needsSession(forWakeDayContaining: wake, timeZone: .gmt))
  }

  @Test func `historical backfill rejects a chart even when the wake day is before the cutoff`() async throws {
    let store = SleepSummaryStore(storage: .init(directory: directory.url))
    let cutoff = midnight.addingTimeInterval(86400)
    let older = cursor(anchor: Data([1]), end: cutoff)
    let invalid = try changes(session(), cursor: older)
    await #expect(throws: SleepSummaryStore.StoreError.invalidWakeDate) {
      try await store.apply(invalid, timeZone: .gmt, scope: .older)
    }
    #expect(try await store.cursor(scope: .older) == nil)
    #expect(try await store.count() == 0)
  }

  @Test func `damaged stages request a single day repair while retaining the recent cursor`() async throws {
    let store = SleepSummaryStore(storage: .init(directory: directory.url))
    let initial = try session()
    let wake = initial.summary.endDate
    let recent = cursor(anchor: Data([1]))
    let repair = changes(initial, cursor: recent)
    try await store.apply(repair, timeZone: .gmt, today: wake)
    try await store.storage.open().commit { context in
      let row = try #require(context.fetch(FetchDescriptor<HealthDataSchemaV7.TodaySleep>()).first)
      row.stages = Data([0])
    }

    #expect(try await store.needsSession(forWakeDayContaining: wake, timeZone: .gmt))
    #expect(try await store.cursor() == recent)
    try await store.apply(repair, timeZone: .gmt, today: wake)
    #expect(try await store.session(forWakeDayContaining: wake, timeZone: .gmt) == initial)
    #expect(try await !store.needsSession(forWakeDayContaining: wake, timeZone: .gmt))
  }

  private func session(first: SleepSample.State = .core) throws -> SleepSession {
    let start = midnight.addingTimeInterval(-3600.25)
    let stages = [first, .awake, .deep, .rem].enumerated().map { index, state in
      SleepSample(
        interval: DateInterval(start: start.addingTimeInterval(Double(index) * 1800), duration: 1750.25),
        state: state
      )
    }
    return try #require(SleepSession(stages: stages))
  }

  private func changes(_ session: SleepSession?, cursor: SleepHistoryCursor) -> SleepHistoryChanges {
    let batch = SleepHistoryChanges.Batch(
      wakeDays: midnight ... midnight, summaries: session.map { [$0.summary] } ?? [], todaySession: session
    )
    return SleepHistoryChanges(batches: [batch], cursor: cursor)
  }

  private func cursor(anchor: Data, end: Date? = nil) -> SleepHistoryCursor {
    let start = midnight.addingTimeInterval(-90 * 86400)
    let window = DateInterval(start: start, end: end ?? midnight.addingTimeInterval(3600))
    return SleepHistoryCursor(
      query: .init(anchor: anchor, predicateStart: start, window: window), timeZone: .gmt, sampleDays: [:]
    )
  }
}
