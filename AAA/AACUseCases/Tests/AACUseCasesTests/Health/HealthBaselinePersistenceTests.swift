@testable import AACUseCases
@testable import AAMStorages
import AANModels
import Foundation
import Testing

struct HealthBaselinePersistenceTests {
  @Test(arguments: [TodayHealthMetric.restingHeartRate, .heartRateVariability])
  func `replaying the same samples by product type restores a split baseline without duplicates`(
    metric: TodayHealthMetric
  ) async throws {
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { #expect(throws: Never.self) { try FileManager.default.removeItem(at: directory) } }
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    let now = try Date("2026-12-19T12:00:00Z", strategy: .iso8601)
    let trends = try #require(ReadDailyHealthTrend(now: now, calendar: calendar))
    let history = try #require(HealthHistory.interval(through: now, calendar: calendar))
    let ids = (0 ... 5).map { _ in UUID() }
    func readings(productType: String?) -> [HealthMeasurement] {
      ids.enumerated().map { offset, id in
        let end = now.addingTimeInterval(-Double(offset) * 86400 - 60)
        return HealthMeasurement(
          metric: metric, healthKitUUID: id, ordinal: 0, startDate: end.addingTimeInterval(-60), endDate: end,
          value: 60, sourceIdentifier: "watch", deviceIdentifier: productType ?? (offset == 0 ? "new" : "old")
        )
      }
    }
    let store = HealthMeasurementStore(storage: .init(directory: directory))
    let replay = readings(productType: "Watch2,4")
    let sleep = sleepIntervals(for: replay, calendar: calendar)
    func replace(_ samples: [HealthMeasurement]) async throws {
      let full = HealthMeasurementChanges(scope: .fullWindow, measurements: samples, cursor: nil)
      try await store
        .apply(full, for: metric, in: history, timeZone: .gmt, projectingFrom: trends.queryInterval.start) {
          trends(metric, from: $0, asleepByWakeDay: sleep)
        }
    }
    try await replace(readings(productType: nil))
    #expect(try await store.baseline(for: metric) == nil)
    try await replace(replay)

    let reopened = HealthMeasurementStore(storage: .init(directory: directory))
    let saved = try await reopened.measurements(for: metric, in: history)
    #expect(saved == replay)
    let baseline = try #require(try await reopened.trend(for: metric).baseline)
    #expect(baseline.validDays == 5)
    #expect(baseline.deviceIdentifier == "Watch2,4")
    #expect(trends.readToday(metric, from: saved, asleepByWakeDay: sleep).baseline == baseline)
  }

  @Test(arguments: [TodayHealthMetric.restingHeartRate, .heartRateVariability])
  func `an empty delta can rebuild a missing short baseline from saved samples`(metric: TodayHealthMetric) async throws {
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { #expect(throws: Never.self) { try FileManager.default.removeItem(at: directory) } }
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    let now = try Date("2026-12-19T12:00:00Z", strategy: .iso8601)
    let trends = try #require(ReadDailyHealthTrend(now: now, calendar: calendar))
    let history = try #require(HealthHistory.interval(through: now, calendar: calendar))
    let samples = (1 ... 5).map { offset in
      let end = now.addingTimeInterval(-Double(offset) * 86400)
      return HealthMeasurement(
        metric: metric, healthKitUUID: UUID(), ordinal: 0, startDate: end.addingTimeInterval(-60), endDate: end,
        value: 60, sourceIdentifier: "test", deviceIdentifier: nil
      )
    }
    let sleep = sleepIntervals(for: samples, calendar: calendar)
    let cursor = HealthMeasurementCursor(anchor: Data([1]), predicateStart: history.start, window: history)
    let store = HealthMeasurementStore(storage: .init(directory: directory))
    let legacy = HealthMeasurementChanges(scope: .fullWindow, measurements: samples, cursor: cursor)
    try await store.apply(legacy, for: metric, in: history, timeZone: .gmt) {
      HealthTrend(readings: trends(metric, from: $0, asleepByWakeDay: sleep).readings, baseline: nil)
    }
    let empty = HealthMeasurementChanges(scope: .incremental(replacedParents: []), measurements: [], cursor: cursor)
    let rebuilt = try await store.apply(
      empty, for: metric, in: history, timeZone: .gmt, projectingFrom: trends.queryInterval.start,
      allowProjectionReuse: false
    ) { trends(metric, from: $0, asleepByWakeDay: sleep) }
    #expect(rebuilt)
    #expect(try await store.baseline(for: metric)?.window == .oneWeek)
    let changed = try await store.apply(
      empty, for: metric, in: history, timeZone: .gmt, projectingFrom: trends.queryInterval.start
    ) { trends(metric, from: $0, asleepByWakeDay: sleep) }
    #expect(!changed)
    #expect(try await store.trend(for: metric) == trends(metric, from: samples, asleepByWakeDay: sleep))
    #expect(try await store.cursor(for: metric) == cursor)
  }

  @Test(arguments: [TodayHealthMetric.restingHeartRate, .heartRateVariability])
  func `both screens follow the saved baseline as historical deletions shorten then remove it`(
    metric: TodayHealthMetric
  ) async throws {
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { #expect(throws: Never.self) { try FileManager.default.removeItem(at: directory) } }
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
    let now = try Date("2026-03-20T19:00:00Z", strategy: .iso8601)
    let today = try #require(ReadTodayHealth(now: now, calendar: calendar))
    let trends = try #require(ReadDailyHealthTrend(now: now, calendar: calendar))
    let samples = try (0 ... 21).map { offset in
      let end = try #require(calendar.date(byAdding: .day, value: -offset, to: now.addingTimeInterval(-60)))
      return HealthMeasurement(
        metric: metric, healthKitUUID: UUID(), ordinal: 0, startDate: end.addingTimeInterval(-60), endDate: end,
        value: 50 + Double(offset), sourceIdentifier: "test", deviceIdentifier: "watch"
      )
    }

    let sleep = sleepIntervals(for: samples, calendar: calendar)
    let result = today(metric, from: samples, asleepByWakeDay: sleep)
    let baseline = try #require(result.baseline)
    #expect(baseline.window == .fourWeeks)
    #expect(baseline.range.median == 61)
    #expect(baseline.history.end == calendar.startOfDay(for: now))
    #expect(baseline.history.duration == 28 * 86400 - 3600)
    do {
      let store = HealthMeasurementStore(storage: .init(directory: directory))
      let batch = HealthMeasurementChanges(scope: .fullWindow, measurements: samples, cursor: nil)
      try await store.apply(batch, for: metric, in: trends.queryInterval, timeZone: calendar.timeZone) {
        trends(metric, from: $0, asleepByWakeDay: sleep)
      }
    }

    let reopened = HealthMeasurementStore(storage: .init(directory: directory))
    let saved = try await reopened.measurements(for: metric, in: trends.queryInterval)
    try #require(saved == samples)
    #expect(try await reopened.baseline(for: metric) == baseline)
    #expect(try await reopened.trend(for: metric) == trends(metric, from: saved, asleepByWakeDay: sleep))
    try await verifyDeletions(from: saved, for: metric, in: reopened, trends: trends)
  }

  private func sleepIntervals(for samples: [HealthMeasurement], calendar: Calendar) -> [Date: [DateInterval]] {
    Dictionary(uniqueKeysWithValues: samples.map { sample in
      (calendar.startOfDay(for: sample.endDate), [DateInterval(start: sample.startDate, end: sample.endDate)])
    })
  }

  private func verifyDeletions(
    from saved: [HealthMeasurement],
    for metric: TodayHealthMetric,
    in store: HealthMeasurementStore,
    trends: ReadDailyHealthTrend
  ) async throws {
    let sleep = sleepIntervals(for: saved, calendar: trends.calendar)
    // The index of each saved sample is its age in local days, with today's reading at index zero.
    func delete(_ days: ClosedRange<Int>) async throws -> PersonalHealthBaseline? {
      let deleted = Set(saved[days].map(\.healthKitUUID))
      let change = HealthMeasurementChanges(
        scope: .incremental(replacedParents: deleted), measurements: [], cursor: nil
      )
      try await store.apply(change, for: metric, in: trends.queryInterval, timeZone: trends.calendar.timeZone) {
        trends(metric, from: $0, asleepByWakeDay: sleep)
      }
      let stored = try await store.measurements(for: metric, in: trends.queryInterval)
      let current = try await store.baseline(for: metric)
      #expect(stored == Array(saved.prefix(days.lowerBound)))
      #expect(current == trends.readToday(metric, from: stored, asleepByWakeDay: sleep).baseline)
      #expect(try await store.trend(for: metric) == trends(metric, from: stored, asleepByWakeDay: sleep))
      return current
    }

    let fortnight = try #require(try await delete(21 ... 21))
    #expect(fortnight.window == .twoWeeks)
    #expect(fortnight.validDays == 14)
    #expect(fortnight.range.median == 57.5)
    #expect(fortnight.history.duration == 14 * 86400 - 3600)

    let week = try #require(try await delete(10 ... 20))
    #expect(week.window == .oneWeek)
    #expect(week.validDays == 7)
    #expect(week.range.median == 54)
    #expect(week.history.duration == 7 * 86400)
    #expect(try await delete(5 ... 9) == nil)
  }
}
