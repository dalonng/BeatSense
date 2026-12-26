@testable import AACUseCases
import AAJServices
@testable import AAMStorages
import AANModels
import Dependencies
import Foundation
import Testing

struct HealthTrendPersistenceTests {
  private let metric = TodayHealthMetric.heartRate

  @Test func `a late sample and a corrected series update persisted days without losing unaffected readings`(
  ) async throws {
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { #expect(throws: Never.self) { try FileManager.default.removeItem(at: directory) } }
    let projection = try projection()
    let window = projection.queryInterval
    let firstDay = window.start
    let nextDay = firstDay.addingTimeInterval(86400)
    let parent = UUID()
    let original = sample(at: firstDay, value: 50, parent: parent)
    let extra = sample(at: firstDay.addingTimeInterval(1), value: 70, parent: parent, ordinal: 1)
    let unaffected = sample(at: nextDay, value: 75)
    let initial = HealthMeasurementChanges(
      scope: .fullWindow, measurements: [original, extra, unaffected], cursor: cursor(1, in: window)
    )
    do {
      let store = HealthMeasurementStore(storage: .init(directory: directory))
      try await store.apply(initial, for: metric, in: window) { projection(metric, from: $0) }
      #expect(try await store.trend(for: metric).readings.map(\.value) == [60, 75])
    }

    let reopened = HealthMeasurementStore(storage: .init(directory: directory))
    #expect(try await reopened.cursor(for: metric) == initial.cursor)
    #expect(try await reopened.cursor(for: .restingHeartRate) == nil)
    let correction = sample(at: firstDay, value: 80, parent: parent)
    let late = sample(at: firstDay.addingTimeInterval(15), value: 90)
    let delta = HealthMeasurementChanges(
      scope: .incremental(replacedParents: [parent, late.healthKitUUID]),
      measurements: [correction, late], cursor: cursor(2, in: window)
    )
    for _ in 0 ..< 2 {
      try await reopened.apply(delta, for: metric, in: window) { projection(metric, from: $0) }
    }
    let saved = HealthMeasurementStore(storage: .init(directory: directory))
    #expect(try await saved.cursor(for: metric) == delta.cursor)
    #expect(try await saved.measurements(for: metric, in: window) == [unaffected, late, correction])
    #expect(try await saved.trend(for: metric).readings == [
      DailyHealthValue(day: firstDay, value: 85), DailyHealthValue(day: nextDay, value: 75),
    ])
    let removal = HealthMeasurementChanges(
      scope: .incremental(replacedParents: [parent, late.healthKitUUID]),
      measurements: [], cursor: cursor(3, in: window)
    )
    try await saved.apply(removal, for: metric, in: window) { projection(metric, from: $0) }
    #expect(try await saved.trend(for: metric).readings == [DailyHealthValue(day: nextDay, value: 75)])
    #expect(try await saved.measurements(for: metric, in: window) == [unaffected])
  }

  @Test func `empty deltas preserve the projection while a verified empty window clears it`() async throws {
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { #expect(throws: Never.self) { try FileManager.default.removeItem(at: directory) } }
    let store = HealthMeasurementStore(storage: .init(directory: directory))
    let projection = try projection()
    let window = projection.queryInterval
    let original = sample(at: window.start, value: 60)
    let initial = HealthMeasurementChanges(scope: .fullWindow, measurements: [original], cursor: cursor(1, in: window))
    try await store.apply(initial, for: metric, in: window) { projection(metric, from: $0) }
    let empty = HealthMeasurementChanges(
      scope: .incremental(replacedParents: []), measurements: [], cursor: cursor(2, in: window)
    )
    try await store.apply(empty, for: metric, in: window) { _ in
      Issue.record("An unchanged window should reuse the persisted projection.")
      return HealthTrend(readings: [], baseline: nil)
    }
    let saved = try await store.trend(for: metric)
    #expect(saved.readings == [DailyHealthValue(day: window.start, value: 60)])
    let reset = HealthMeasurementChanges(scope: .fullWindow, measurements: [], cursor: nil)
    await #expect(throws: HealthMeasurementStore.StoreError.invalidTrend) {
      try await store.apply(reset, for: metric, in: window) { _ in
        HealthTrend(readings: [DailyHealthValue(day: window.end, value: .nan)], baseline: nil)
      }
    }
    #expect(try await store.cursor(for: metric) == empty.cursor)
    #expect(try await store.trend(for: metric) == saved)
    #expect(try await store.measurements(for: metric, in: window) == [original])
    try await store.apply(reset, for: metric, in: window) { projection(metric, from: $0) }
    #expect(try await store.cursor(for: metric) == nil)
    #expect(try await store.trend(for: metric).readings.isEmpty)
    #expect(try await store.measurements(for: metric, in: window).isEmpty)
  }

  @Test func `empty deltas rebuild legacy respiratory readings as daily means and then reuse them`() async throws {
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { #expect(throws: Never.self) { try FileManager.default.removeItem(at: directory) } }
    let metric = TodayHealthMetric.respiratoryRate
    let projection = try projection()
    let firstDay = projection.queryInterval.start
    let history = try #require(HealthHistory.interval(
      through: projection.queryInterval.end,
      calendar: projection.calendar
    ))
    let samples = [
      sample(metric, at: firstDay.addingTimeInterval(60), value: 18),
      sample(metric, at: firstDay, value: 12),
      sample(metric, at: firstDay.addingTimeInterval(-1), value: 16),
    ]
    let legacy = DailyHealthValue(day: firstDay, value: 18)
    do {
      let store = HealthMeasurementStore(storage: .init(directory: directory))
      let initial = HealthMeasurementChanges(scope: .fullWindow, measurements: samples, cursor: cursor(1, in: history))
      try await store.apply(initial, for: metric, in: history, timeZone: .gmt, projectingFrom: firstDay) { _ in
        HealthTrend(readings: [legacy], baseline: nil)
      }
    }

    let reopened = HealthMeasurementStore(storage: .init(directory: directory))
    #expect(try await reopened.trend(for: metric).readings == [legacy])
    let empty = HealthMeasurementChanges(
      scope: .incremental(replacedParents: []), measurements: [], cursor: cursor(2, in: history)
    )
    let rebuilt = try await reopened.apply(
      empty, for: metric, in: history, timeZone: .gmt, projectingFrom: firstDay, allowProjectionReuse: false
    ) { projection(metric, from: $0) }
    #expect(rebuilt)
    let expected = DailyHealthValue(day: firstDay, value: 15)
    #expect(try await reopened.trend(for: metric).readings == [expected])
    let changed = try await reopened.apply(empty, for: metric, in: history, timeZone: .gmt, projectingFrom: firstDay) {
      projection(metric, from: $0)
    }
    #expect(!changed)
    #expect(try await reopened.trend(for: metric).readings == [expected])
    #expect(try await reopened.measurements(for: metric, in: history) == samples)
    #expect(try await reopened.cursor(for: metric) == empty.cursor)
  }

  @Test func `midnight advances the local projection even with no incoming samples`() async throws {
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { #expect(throws: Never.self) { try FileManager.default.removeItem(at: directory) } }
    let store = HealthMeasurementStore(storage: .init(directory: directory))
    let initial = try projection()
    let window = initial.queryInterval
    let old = sample(at: window.start, value: 50)
    let recent = sample(at: window.start.addingTimeInterval(86400), value: 70)
    let batch = HealthMeasurementChanges(scope: .fullWindow, measurements: [recent, old], cursor: cursor(1, in: window))
    try await store.apply(batch, for: metric, in: window, timeZone: .gmt) { initial(metric, from: $0) }
    let now = window.end.addingTimeInterval(86400)
    let next = try #require(ReadDailyHealthTrend(now: now, calendar: initial.calendar))
    let delta = HealthMeasurementChanges(
      scope: .incremental(replacedParents: []), measurements: [], cursor: cursor(2, in: next.queryInterval)
    )
    try await store.apply(delta, for: metric, in: next.queryInterval, timeZone: .gmt) { next(metric, from: $0) }
    #expect(try await store.trend(for: metric).readings == [DailyHealthValue(day: recent.endDate, value: 70)])
    #expect(try await store.measurements(for: metric, in: window) == [recent, old])
  }

  @Test(arguments: [false, true])
  func `the resting heart rate card can show yesterday but the day chart uses only today's end dates`(
    hasReadingToday: Bool
  ) async throws {
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { #expect(throws: Never.self) { try FileManager.default.removeItem(at: directory) } }
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "Asia/Tokyo"))
    let now = try Date("2026-12-14T04:00:00Z", strategy: .iso8601)
    let day = try #require(calendar.dateInterval(of: .day, for: now))
    let today = try #require(ReadTodayHealth(now: now, calendar: calendar))
    let trends = try #require(ReadDailyHealthTrend(now: now, calendar: calendar))
    let metric = TodayHealthMetric.restingHeartRate
    let end = day.start.addingTimeInterval(hasReadingToday ? 3600 : -3600)
    let sample = HealthMeasurement(
      metric: metric, healthKitUUID: UUID(), ordinal: 0, startDate: end.addingTimeInterval(-60),
      endDate: end, value: 60, sourceIdentifier: "test", deviceIdentifier: nil
    )
    let store = HealthMeasurementStore(storage: .init(directory: directory))
    let batch = HealthMeasurementChanges(scope: .fullWindow, measurements: [sample], cursor: nil)
    try await store.apply(batch, for: metric, in: trends.queryInterval, timeZone: calendar.timeZone) {
      trends(metric, from: $0)
    }

    let recent = try await store.measurements(for: metric, in: today.queryInterval(for: metric))
    guard case let .restingHeartRate(latest, _) = today(metric, from: recent).reading else {
      Issue.record("Expected a resting heart rate card.")
      return
    }
    #expect(latest?.date == end)
    #expect(try await store.trend(for: metric).readings == [
      DailyHealthValue(day: calendar.startOfDay(for: end), value: 60),
    ])
    var timeline = IntradayHealthTimeline(interval: day)
    for reading in try await store.measurements(for: metric, in: DateInterval(start: day.start, end: now)) {
      timeline.add(reading)
    }
    let expected = hasReadingToday ? [IntradayHealthPoint(date: end, value: 60)] : []
    #expect(timeline.points == expected)
  }

  private func projection() throws -> ReadDailyHealthTrend {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    let now = try Date("2026-03-20T19:00:00Z", strategy: .iso8601)
    return try #require(ReadDailyHealthTrend(now: now, calendar: calendar))
  }

  private func cursor(_ number: UInt8, in window: DateInterval) -> HealthMeasurementCursor {
    HealthMeasurementCursor(anchor: Data([number]), predicateStart: window.start, window: window)
  }

  private func sample(
    _ metric: TodayHealthMetric = .heartRate, at date: Date, value: Double, parent: UUID = UUID(), ordinal: Int = 0
  ) -> HealthMeasurement {
    HealthMeasurement(
      metric: metric, healthKitUUID: parent, ordinal: ordinal, startDate: date, endDate: date,
      value: value, sourceIdentifier: "test", deviceIdentifier: nil
    )
  }
}

extension HealthTrendPersistenceTests {
  @Test func `cold preview uses committed days without verifying the repository or exposing an unfinished import`(
  ) async throws {
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { #expect(throws: Never.self) { try FileManager.default.removeItem(at: directory) } }
    let history = try projection()
    let window = history.queryInterval
    let context = HealthDateContext(now: window.end, calendar: history.calendar)
    let day = window.start + 86400
    let original = sample(at: day + 30, value: 62)
    let committed = HealthMeasurementChanges(
      scope: .fullWindow, measurements: [original], cursor: cursor(1, in: window)
    )
    let pending = HealthMeasurementChanges(
      scope: .fullWindow, measurements: [sample(at: day + 60, value: 90)], cursor: cursor(2, in: window), hasMore: true
    )
    do {
      let store = HealthMeasurementStore(storage: .init(directory: directory))
      for page in [committed, pending] {
        try await store.apply(page, for: metric, in: window, timeZone: .gmt) { history(metric, from: $0) }
      }
    }

    let storage = HealthDataStore(directory: directory)
    let store = HealthMeasurementStore(storage: storage)
    try await withDependencies {
      $0.healthMeasurementRepository = HealthMeasurementRepository(store: store)
      $0.sleepSummaryRepository = SleepSummaryRepository(store: SleepSummaryStore(storage: storage))
    } operation: {
      let read = RefreshHealthTrends()
      let preview = try #require(await read.preview(context: context))
      #expect(preview.snapshot.interval == history.interval)
      #expect(preview.snapshot.series == [metric: .readings([.init(day: day, value: 62)])])
      #expect(preview.sleepDuration == nil)
      #expect(try await store.cursor(for: metric) == committed.cursor)
      #expect(try await store.resumeCursor(for: metric) == pending.cursor)
      await #expect(throws: (any Error).self) {
        _ = try await read.read(for: metric, in: history.interval, calendar: history.calendar)
      }
      let rollback = HealthDateContext(now: context.now - 1, calendar: context.calendar)
      #expect(await read.preview(context: rollback) == nil)
      var otherZone = context.calendar
      otherZone.timeZone = try #require(TimeZone(identifier: "Europe/London"))
      #expect(await read.preview(context: .init(now: context.now, calendar: otherZone)) == nil)
    }
  }

  @Test func `a newer day previews overlapping points without carrying forward old baselines`() async throws {
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { #expect(throws: Never.self) { try FileManager.default.removeItem(at: directory) } }
    let history = try projection()
    let window = history.queryInterval
    let metric = TodayHealthMetric.restingHeartRate
    let store = HealthMeasurementStore(storage: .init(directory: directory))
    let samples = (0 ... 5).map { sample(metric, at: window.end - Double($0 * 86400 + 60), value: 55) }
      + [sample(metric, at: window.start, value: 61)]
    let changes = HealthMeasurementChanges(scope: .fullWindow, measurements: samples, cursor: cursor(1, in: window))
    try await store.apply(changes, for: metric, in: window, timeZone: .gmt) { history(metric, from: $0) }
    let sameDay = try await store.previewTrends(in: window, calendar: history.calendar)
    let cached = try #require(sameDay[metric])
    #expect(cached.baseline != nil)
    #expect(cached.readings.first?.day == window.start)
    let tomorrow = try #require(ReadDailyHealthTrend(now: window.end + 86400, calendar: history.calendar))
    let shifted = try await store.previewTrends(in: tomorrow.queryInterval, calendar: history.calendar)
    let next = try #require(shifted[metric])
    #expect(next.readings == Array(cached.readings.dropFirst()))
    #expect(next.baseline == nil)
    #expect(try await store.trend(for: metric) == cached)
  }
}
