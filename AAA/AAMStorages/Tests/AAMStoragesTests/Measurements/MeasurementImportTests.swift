@testable import AAMStorages
import AANModels
import Foundation
import Testing

struct MeasurementImportTests {
  private let directory = TemporaryStoreDirectory()
  private let metric = TodayHealthMetric.heartRate
  private let window = DateInterval(start: Date(timeIntervalSince1970: 1_700_000_000), duration: 90 * 86400)
  private var firstChartDay: Date {
    window.start.addingTimeInterval(60 * 86400)
  }

  @Test func `storage summaries separate committed history from staged pages by metric`() async throws {
    let store = open()
    let empty = try await store.storageSummaries()
    #expect(empty.map(\.metric) == TodayHealthMetric.allCases)
    for item in empty {
      #expect(item.records.count == 0)
      #expect(item.records.earliest == nil)
      #expect(item.records.latest == nil)
      #expect(!item.records.hasRecentAnchor)
      #expect(!item.records.hasOlderAnchor)
    }

    let recent = sample(day: 85)
    let old = sample(day: -365)
    let archive = DateInterval(start: old.endDate, end: window.start)
    let backfill = HealthMeasurementChanges(
      scope: .incremental(replacedParents: [old.healthKitUUID]), measurements: [old],
      cursor: .init(anchor: Data([3]), predicateStart: archive.start, window: archive)
    )
    try await apply(.init(scope: .fullWindow, measurements: [recent], cursor: cursor(1)), to: store)
    try await store.applyOlderPage(backfill, for: metric, before: window.start, timeZone: .gmt)
    try await apply(.init(
      scope: .fullWindow, measurements: [sample(day: 88), sample(day: 89)], cursor: cursor(2), hasMore: true
    ), to: store)

    let summaries = try await store.storageSummaries()
    let summary = try #require(summaries.first { $0.metric == metric })
    #expect(summary.records.count == 2)
    #expect(summary.records.earliest == old.endDate)
    #expect(summary.records.latest == recent.endDate)
    #expect(summary.records.hasRecentAnchor)
    #expect(summary.records.hasOlderAnchor)
    #expect(summary.dailyValueCount == 1)
    #expect(summary.stagedPageCount == 1)
    for other in summaries where other.metric != metric {
      #expect(other.records.count == 0)
      #expect(other.dailyValueCount == 0)
      #expect(other.stagedPageCount == 0)
      #expect(!other.records.hasRecentAnchor)
      #expect(!other.records.hasOlderAnchor)
    }
  }

  @Test func `reopen between pages keeps the old projection until the final transaction succeeds`() async throws {
    let old = sample(day: 80)
    let older = sample(day: 5)
    let removed = sample(day: 75)
    let recent = sample(day: 89)
    let lastGood = HealthMeasurementChanges(scope: .fullWindow, measurements: [old], cursor: cursor(1))
    let first = HealthMeasurementChanges(
      scope: .fullWindow, measurements: [older, removed], cursor: cursor(2), hasMore: true
    )
    let second = HealthMeasurementChanges(
      scope: .incremental(replacedParents: [removed.healthKitUUID]), measurements: [], cursor: cursor(3), hasMore: true
    )
    do {
      let store = open()
      try await apply(lastGood, to: store)
      try await apply(first, to: store)
      #expect(try await store.resumeCursor(for: metric) == first.cursor)
      #expect(try await store.cursor(for: metric) == lastGood.cursor)
      #expect(try await store.resumeCursor(for: .bloodOxygen) == nil)
    }
    do {
      let store = open()
      #expect(try await store.resumeCursor(for: metric) == first.cursor)
      try await apply(second, to: store)
      #expect(try await store.measurements(for: metric, in: window) == [old])
      #expect(try await store.trend(for: metric).readings.map(\.day) == [old.endDate])
    }
    let last = HealthMeasurementChanges(
      scope: .incremental(replacedParents: [recent.healthKitUUID]), measurements: [recent], cursor: cursor(4)
    )
    do {
      let store = open()
      await #expect(throws: HealthMeasurementStore.StoreError.invalidTrend) {
        try await store.apply(last, for: metric, in: window, projectingFrom: firstChartDay) { _ in
          HealthTrend(readings: [DailyHealthValue(day: window.end, value: .nan)], baseline: nil)
        }
      }
      #expect(try await store.resumeCursor(for: metric) == second.cursor)
      #expect(try await store.cursor(for: metric) == lastGood.cursor)
      try await apply(last, to: store)
    }
    let reopened = open()
    #expect(try await reopened.resumeCursor(for: metric) == last.cursor)
    #expect(try await reopened.cursor(for: metric) == last.cursor)
    #expect(try await reopened.measurements(for: metric, in: window) == [recent, older])
    #expect(try await reopened.trend(for: metric).readings.map(\.day) == [recent.endDate])
    try await apply(HealthMeasurementChanges(
      scope: .incremental(replacedParents: [older.healthKitUUID]), measurements: [], cursor: cursor(5)
    ), to: reopened)
    #expect(try await reopened.measurements(for: metric, in: window) == [recent])
    #expect(try await reopened.trend(for: metric).readings.map(\.day) == [recent.endDate])
  }

  @Test func `an invalidated anchor discards unfinished pages and a later delta cannot resurrect them`() async throws {
    let store = open()
    let first = HealthMeasurementChanges(
      scope: .fullWindow,
      measurements: [sample(day: 2)],
      cursor: cursor(1),
      hasMore: true
    )
    try await apply(first, to: store)
    try await apply(.init(scope: .fullWindow, measurements: [], cursor: nil), to: store)
    #expect(try await store.resumeCursor(for: metric) == nil)
    #expect(try await store.measurements(for: metric, in: window).isEmpty)
    let recent = sample(day: 82)
    try await apply(.init(scope: .fullWindow, measurements: [recent], cursor: cursor(3)), to: store)
    let late = sample(day: 12)
    let delta = HealthMeasurementChanges(
      scope: .incremental(replacedParents: [late.healthKitUUID]), measurements: [late], cursor: cursor(4), hasMore: true
    )
    try await apply(delta, to: store)
    try await apply(.init(scope: .incremental(replacedParents: []), measurements: [], cursor: cursor(5)), to: store)
    #expect(try await store.measurements(for: metric, in: window) == [recent, late])
    #expect(try await store.trend(for: metric).readings.map(\.day) == [recent.endDate])
  }

  @Test func `a resumed import and later empty delta respect the moving chart window`() async throws {
    let expired = sample(day: 0)
    let edge = sample(day: 61)
    let recent = sample(day: 89)
    try await apply(.init(
      scope: .fullWindow, measurements: [expired, edge, recent], cursor: cursor(1), hasMore: true
    ), to: open())

    let store = open()
    for offset in 1 ... 2 {
      let shift = Double(offset * 86400)
      let next = DateInterval(start: window.start.addingTimeInterval(shift), duration: window.duration)
      let anchor = HealthMeasurementCursor(
        anchor: Data([UInt8(offset + 1)]), predicateStart: window.start, window: next
      )
      let delta = HealthMeasurementChanges(scope: .incremental(replacedParents: []), measurements: [], cursor: anchor)
      try await store.apply(delta, for: metric, in: next, projectingFrom: firstChartDay.addingTimeInterval(shift)) {
        HealthTrend(readings: $0.map { DailyHealthValue(day: $0.endDate, value: $0.value) }, baseline: nil)
      }
      let days = try await store.trend(for: metric).readings.map(\.day).sorted()
      #expect(days == (offset == 1 ? [edge.endDate, recent.endDate] : [recent.endDate]))
      #expect(try await store.measurements(for: metric, in: window) == [recent, edge])
      #expect(try await store.resumeCursor(for: metric) == anchor)
    }
  }

  @Test func `older pages resume after reopening without replacing current readings or the recent cursor`(
  ) async throws {
    let recent = sample(day: 89)
    let oldest = sample(day: -370)
    let archive = DateInterval(start: window.start.addingTimeInterval(-400 * 86400), end: window.start)
    let first = HealthMeasurementCursor(anchor: Data([7]), predicateStart: archive.start, window: archive)
    let second = HealthMeasurementCursor(anchor: Data([8]), predicateStart: archive.start, window: archive)
    let page = HealthMeasurementChanges(
      scope: .incremental(replacedParents: [oldest.healthKitUUID]), measurements: [oldest], cursor: first, hasMore: true
    )
    do {
      let store = open()
      try await apply(.init(scope: .fullWindow, measurements: [recent], cursor: cursor(1)), to: store)
      try await store.applyOlderPage(page, for: metric, before: window.start, timeZone: .gmt)
    }
    let store = open()
    #expect(try await store.cursor(for: metric, scope: .older) == first)
    #expect(try await store.resumeCursor(for: metric) == cursor(1))
    #expect(try await store.cursor(for: .bloodOxygen, scope: .older) == nil)
    try await store.applyOlderPage(page, for: metric, before: window.start, timeZone: .gmt)
    let boundary = sample(day: 0)
    let invalid = HealthMeasurementChanges(
      scope: .incremental(replacedParents: [oldest.healthKitUUID, boundary.healthKitUUID]),
      measurements: [boundary], cursor: second
    )
    await #expect(throws: HealthMeasurementStore.StoreError.invalidMeasurement) {
      try await store.applyOlderPage(invalid, for: metric, before: window.start, timeZone: .gmt)
    }
    #expect(try await store.cursor(for: metric, scope: .older) == first)
    #expect(try await store.measurements(for: metric, in: archive) == [oldest])
    let deletion = HealthMeasurementChanges(
      scope: .incremental(replacedParents: [oldest.healthKitUUID, recent.healthKitUUID]),
      measurements: [], cursor: second
    )
    try await store.applyOlderPage(deletion, for: metric, before: window.start, timeZone: .gmt)
    #expect(try await store.measurements(for: metric, in: archive).isEmpty)
    #expect(try await store.cursor(for: metric, scope: .older) == second)
    #expect(try await store.measurements(for: metric, in: window) == [recent])
    #expect(try await store.trend(for: metric).readings.map(\.day) == [recent.endDate])
    #expect(try await store.cursor(for: metric) == cursor(1))
  }
}

extension MeasurementImportTests {
  @Test func `traced imports distinguish unordered projection from ordered reads and empty reuse`() async throws {
    let store = open()
    let early = sample(day: 80)
    let late = sample(day: 82)
    let trace = MeasurementSyncTrace()
    let changes = HealthMeasurementChanges(scope: .fullWindow, measurements: [early, late], cursor: cursor(1))
    try await store.apply(changes, for: metric, in: window, requiresNewestFirst: false, trace: trace) { samples in
      #expect(samples == [early, late])
      return HealthTrend(readings: [], baseline: nil)
    }
    let first = trace.snapshot
    #expect(first.fullWindow && first.skippedSort)
    #expect(first.durations[.sort] == nil)
    #expect(first.mergedCount == 2)
    #expect(try await store.measurements(for: metric, in: window) == [late, early])

    let delta = MeasurementSyncTrace()
    let added = sample(day: 81)
    let update = HealthMeasurementChanges(
      scope: .incremental(replacedParents: [added.healthKitUUID]), measurements: [added], cursor: cursor(2)
    )
    try await store.apply(update, for: metric, in: window, trace: delta) { samples in
      #expect(samples == [late, added, early])
      return HealthTrend(readings: [], baseline: nil)
    }
    let result = delta.snapshot
    #expect(!result.fullWindow && !result.skippedSort)
    #expect(result.deltaCount == 1 && result.mergedCount == 3 && result.fetchedCount == 2)
    for phase in MeasurementSyncTrace.Phase.allCases where phase != .decode {
      #expect(result.durations[phase] != nil)
    }

    let empty = MeasurementSyncTrace()
    let noChange = HealthMeasurementChanges(
      scope: .incremental(replacedParents: []), measurements: [], cursor: cursor(3)
    )
    let changed = try await store.apply(noChange, for: metric, in: window, trace: empty) { _ in
      Issue.record("A reusable empty delta should not project")
      return HealthTrend(readings: [], baseline: nil)
    }
    #expect(!changed)
    #expect(empty.snapshot.durations[.reconciliation] == nil)
    #expect(empty.snapshot.durations[.save] != nil)
  }

  @Test func `paged diagnostics count the final input once`() async throws {
    let store = open()
    let trace = MeasurementSyncTrace()
    let last = sample(day: 82)
    let pages = [
      HealthMeasurementChanges(scope: .fullWindow, measurements: [sample(day: 80)], cursor: cursor(1), hasMore: true),
      HealthMeasurementChanges(
        scope: .incremental(replacedParents: [last.healthKitUUID]), measurements: [last], cursor: cursor(2)
      ),
    ]
    for page in pages {
      try await store.apply(page, for: metric, in: window, trace: trace) { _ in
        HealthTrend(readings: [], baseline: nil)
      }
    }
    let result = trace.snapshot
    #expect(result.pages == 2 && result.fullWindow)
    #expect(result.deltaCount == 2 && result.mergedCount == 2)
    #expect(result.durations[.decode] != nil)
  }
}

private extension MeasurementImportTests {
  func open() -> HealthMeasurementStore {
    HealthMeasurementStore(storage: .init(directory: directory.url))
  }

  func cursor(_ number: UInt8) -> HealthMeasurementCursor {
    HealthMeasurementCursor(anchor: Data([number]), predicateStart: window.start, window: window)
  }

  func sample(day: Int) -> HealthMeasurement {
    let date = window.start.addingTimeInterval(Double(day * 86400))
    return HealthMeasurement(
      metric: metric,
      healthKitUUID: UUID(),
      ordinal: 0,
      startDate: date,
      endDate: date,
      value: 60,
      sourceIdentifier: "test",
      deviceIdentifier: nil
    )
  }

  func apply(_ changes: HealthMeasurementChanges, to store: HealthMeasurementStore) async throws {
    try await store.apply(changes, for: metric, in: window, projectingFrom: firstChartDay) { samples in
      #expect(!changes.hasMore)
      return HealthTrend(readings: samples.map { DailyHealthValue(day: $0.endDate, value: $0.value) }, baseline: nil)
    }
  }
}
