@testable import AAMStorages
import AANModels
import Foundation
import Testing

struct SleepSummaryStorageTests {
  private let storeDirectory = TemporaryStoreDirectory()
  private let wakeTime = Date(timeIntervalSinceReferenceDate: 7 * 3600 + 0.25)

  @Test func `reopening preserves each wake day and only the revised stages for a replaced day`() async throws {
    let directory = storeDirectory.url

    let first = summary(ending: wakeTime, stages: [.deep: 1800, .rem: 600])
    let next = summary(
      ending: wakeTime.addingTimeInterval(24 * 3600),
      stages: [.asleep: 300, .awake: 60, .core: 1800, .deep: 900, .rem: 450]
    )
    let revised = summary(ending: wakeTime.addingTimeInterval(3600), stages: [.core: 1800.5, .awake: 0])
    do {
      let store = SleepSummaryStore(storage: .init(directory: directory))
      try await store.save(first, timeZone: .gmt)
      try await store.save(next, timeZone: .gmt)
      try await store.save(revised, timeZone: .gmt)
      try await store.save(revised, timeZone: .gmt)
    }

    let reopened = SleepSummaryStore(storage: .init(directory: directory))
    #expect(try await reopened.summary(forWakeDayContaining: wakeTime, timeZone: .gmt) == revised)
    #expect(try await reopened.summary(forWakeDayContaining: next.endDate, timeZone: .gmt) == next)
    #expect(try directory.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
  }

  @Test func `wake day follows the selected time zone across midnight and the repeated hour`() async throws {
    let zone = try #require(TimeZone(identifier: "America/Los_Angeles"))
    let start = try Date("2026-11-01T06:30:00Z", strategy: .iso8601) // October 31, 23:30 PDT
    let end = try Date("2026-11-01T15:30:00Z", strategy: .iso8601) // November 1, 07:30 PST
    let late = try Date("2026-11-02T07:30:00Z", strategy: .iso8601) // November 1, 23:30 PST
    let night = SleepSummary(startDate: start, endDate: end, stageDurations: [.asleep: end.timeIntervalSince(start)])
    let store = SleepSummaryStore(storage: .init(directory: storeDirectory.url))
    try await store.save(night, timeZone: zone)

    #expect(try await store.summary(forWakeDayContaining: start, timeZone: zone) == nil)
    #expect(try await store.summary(forWakeDayContaining: late, timeZone: zone) == night)
    #expect(try await store.summary(forWakeDayContaining: late, timeZone: .gmt) == nil)

    let revised = summary(ending: late, stages: [.deep: 450])
    try await store.save(revised, timeZone: zone)
    #expect(try await store.summary(forWakeDayContaining: end, timeZone: .gmt) == revised)
    #expect(try await store.summary(forWakeDayContaining: late, timeZone: .gmt) == nil)
  }

  @Test func `invalid durations and reversed intervals leave the saved day intact`() async throws {
    let store = SleepSummaryStore(storage: .init(directory: storeDirectory.url))
    let valid = summary(ending: wakeTime, stages: [.asleep: 1800])
    try await store.save(valid, timeZone: .gmt)

    for invalid in [
      summary(ending: wakeTime, stages: [.core: -1]),
      summary(ending: wakeTime, stages: [.awake: .nan]),
      summary(ending: wakeTime, stages: [.asleep: .infinity]),
      summary(ending: wakeTime, stages: [.deep: 5 * 3600, .core: 4 * 3600]),
      SleepSummary(startDate: wakeTime.addingTimeInterval(60), endDate: wakeTime, stageDurations: [:]),
    ] {
      await #expect(throws: SleepSummaryStore.StoreError.invalidSummary) {
        try await store.save(invalid, timeZone: .gmt)
      }
    }
    #expect(try await store.summary(forWakeDayContaining: wakeTime, timeZone: .gmt) == valid)
  }

  @Test func `a cancelled task can save and read a sleep summary`() async throws {
    let directory = storeDirectory.url
    let expected = summary(ending: wakeTime, stages: [.core: 1500, .rem: 300])

    try await withThrowingTaskGroup(of: Void.self) { group in
      group.cancelAll()
      group.addTask {
        try #require(Task.isCancelled)
        let store = SleepSummaryStore(storage: .init(directory: directory))
        try await store.save(expected, timeZone: .gmt)
        #expect(try await store.summary(forWakeDayContaining: expected.endDate, timeZone: .gmt) == expected)
      }
      try await group.waitForAll()
    }
    let reopened = SleepSummaryStore(storage: .init(directory: directory))
    #expect(try await reopened.summary(forWakeDayContaining: wakeTime, timeZone: .gmt) == expected)
  }

  @Test func `batch reconciliation replaces visible days and removes gaps within its window`() async throws {
    let zone = try #require(TimeZone(secondsFromGMT: 14 * 3600))
    let first = try Date("2026-12-01T10:00:00Z", strategy: .iso8601) // December 2 at local midnight.
    let day: TimeInterval = 24 * 3600
    let previous = summary(ending: first.addingTimeInterval(-1), stages: [.asleep: 120])
    let original = summary(ending: first, stages: [.deep: 240])
    let missing = summary(ending: first.addingTimeInterval(day), stages: [.core: 360])
    let last = summary(ending: first.addingTimeInterval(3 * day - 1), stages: [.rem: 480])
    let following = summary(ending: first.addingTimeInterval(3 * day), stages: [.asleep: 600])
    let revised = summary(ending: first.addingTimeInterval(300), stages: [.awake: 30, .core: 180])
    let store = SleepSummaryStore(storage: .init(directory: storeDirectory.url))
    for night in [previous, original, missing, following] {
      try await store.save(night, timeZone: zone)
    }

    for _ in 0 ..< 2 {
      try await store.replace(
        [last, revised],
        from: first,
        through: first.addingTimeInterval(2 * day),
        timeZone: zone
      )
    }
    let reopened = SleepSummaryStore(storage: .init(directory: storeDirectory.url))
    for night in [previous, revised, last, following] {
      #expect(try await reopened.summary(forWakeDayContaining: night.endDate, timeZone: zone) == night)
    }
    #expect(try await reopened.summary(forWakeDayContaining: missing.endDate, timeZone: zone) == nil)

    try await reopened.replace([], from: first, through: last.endDate, timeZone: zone)
    for night in [revised, last] {
      #expect(try await reopened.summary(forWakeDayContaining: night.endDate, timeZone: zone) == nil)
    }
    for night in [previous, following] {
      #expect(try await reopened.summary(forWakeDayContaining: night.endDate, timeZone: zone) == night)
    }
  }

  @Test func `invalid or cancelled reconciliations preserve the previously saved window`() async throws {
    let store = SleepSummaryStore(storage: .init(directory: storeDirectory.url))
    let original = summary(ending: wakeTime, stages: [.asleep: 240])
    let corrected = summary(ending: wakeTime, stages: [.rem: 180])
    try await store.save(original, timeZone: .gmt)
    for rejected in [
      [corrected, original],
      [corrected, summary(ending: wakeTime.addingTimeInterval(24 * 3600), stages: [.core: 60])],
      [corrected, summary(ending: wakeTime, stages: [.awake: .nan])],
    ] {
      await #expect(throws: SleepSummaryStore.StoreError.invalidSummary) {
        try await store.replace(rejected, from: wakeTime, through: wakeTime, timeZone: .gmt)
      }
    }
    await #expect(throws: SleepSummaryStore.StoreError.invalidWakeDate) {
      try await store.replace(
        [],
        from: wakeTime,
        through: wakeTime.addingTimeInterval(-24 * 3600),
        timeZone: .gmt
      )
    }
    await withTaskGroup(of: Void.self) { group in
      group.cancelAll()
      group.addTask {
        await #expect(throws: CancellationError.self) {
          try await store.replace([], from: wakeTime, through: wakeTime, timeZone: .gmt)
        }
      }
    }
    #expect(try await store.summary(forWakeDayContaining: wakeTime, timeZone: .gmt) == original)
  }

  private func summary(ending end: Date, stages: [SleepSample.State: TimeInterval]) -> SleepSummary {
    SleepSummary(startDate: end.addingTimeInterval(-8 * 3600), endDate: end, stageDurations: stages)
  }
}
