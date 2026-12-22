@testable import AAMStorages
import AANModels
import Foundation
import SwiftData
import Testing

struct PersonalBaselineStorageTests {
  private let directory = TemporaryStoreDirectory()
  private let today = Date(timeIntervalSinceReferenceDate: 0)
  private var interval: DateInterval {
    DateInterval(start: today.addingTimeInterval(-28 * 86400), end: today.addingTimeInterval(3600))
  }

  @Test(arguments: [TodayHealthMetric.restingHeartRate, .heartRateVariability])
  func `reopens the latest baseline and clears it when coverage drops`(metric: TodayHealthMetric) async throws {
    let samples = measurements(metric)
    let initial = try baseline(metric, value: 60)
    let updated = try baseline(metric, value: 65)
    do {
      let store = HealthMeasurementStore(storage: .init(directory: directory.url))
      try await store.replace(samples, for: metric, in: interval, baseline: initial)
      #expect(try await store.baseline(for: metric) == initial)
      try await store.replace(measurements(metric, value: 65), for: metric, in: interval, baseline: updated)
    }

    let reopened = HealthMeasurementStore(storage: .init(directory: directory.url))
    #expect(try await reopened.baseline(for: metric) == updated)
    let summaries = try await reopened.storageSummaries()
    let summary = try #require(summaries.first { $0.metric == metric })
    #expect(summary.records.earliest == samples.last?.endDate)
    #expect(summary.records.latest == samples.first?.endDate)
    #expect(summary.baselineValidDays == updated.validDays)
    #expect(summaries.compactMap(\.baselineValidDays).count == 1)
    try await reopened.replace([], for: .heartRate, in: interval)
    #expect(try await reopened.baseline(for: metric) == updated)
    try await reopened.replace(Array(samples.dropFirst()), for: metric, in: interval)
    #expect(try await reopened.baseline(for: metric) == nil)
    #expect(try await reopened.storageSummaries().compactMap(\.baselineValidDays).isEmpty)
    #expect(try await reopened.measurements(for: metric, in: interval).count == 20)
  }

  @Test func `a legacy clock period never appears as a sleep baseline`() async throws {
    let storage = HealthDataStore(directory: directory.url)
    let store = HealthMeasurementStore(storage: storage)
    let metric = TodayHealthMetric.heartRateVariability
    let range = try baseline(metric, value: 60)
    try await storage.open().commit { context in
      let row = HealthDataSchemaV3.Baseline(range, for: metric)
      row.period = 2
      context.insert(row)
    }
    #expect(try await store.baseline(for: metric) == nil)
    try await store.replace(measurements(metric), for: metric, in: interval, baseline: range)
    #expect(try await store.baseline(for: metric) == range)
  }

  @Test func `a sparse VO2 Max deletion commits the cursor and trend only after dropping the stale baseline`()
    async throws
  {
    let history = DateInterval(start: today.addingTimeInterval(-89 * 86400), end: interval.end)
    let samples = [3, 15, 33, 52, 70, 89].map { day in
      let date = today.addingTimeInterval(-Double(day) * 86400)
      return HealthMeasurement(
        metric: .vo2Max, healthKitUUID: UUID(), ordinal: 0, startDate: date, endDate: date,
        value: 42.5, sourceIdentifier: "test", deviceIdentifier: nil
      )
    }
    let days = samples.reversed().map { DailyHealthValue(day: $0.endDate, value: $0.value) }
    let baseline = try PersonalHealthBaseline(
      range: #require(HealthBaselineRange(lowerBound: 42.5, median: 42.5, upperBound: 42.5)),
      history: history, timeZone: .gmt, calculatedAt: history.end, validDays: 5,
      sourceIdentifier: "test", deviceIdentifier: nil, recordingDuration: nil
    )
    let initial = HealthMeasurementChanges(
      scope: .fullWindow, measurements: samples,
      cursor: .init(anchor: Data([1]), predicateStart: history.start, window: history)
    )
    let trend = HealthTrend(readings: days, baseline: baseline)
    do {
      let store = HealthMeasurementStore(storage: .init(directory: directory.url))
      try await store.apply(initial, for: .vo2Max, in: history, timeZone: .gmt) { _ in trend }
    }
    let reopened = HealthMeasurementStore(storage: .init(directory: directory.url))
    #expect(try await reopened.trend(for: .vo2Max) == trend)
    #expect(try await reopened.cursor(for: .restingHeartRate) == nil)
    let deletion = HealthMeasurementChanges(
      scope: .incremental(replacedParents: [samples[0].healthKitUUID]), measurements: [],
      cursor: .init(anchor: Data([2]), predicateStart: history.start, window: history)
    )
    await #expect(throws: HealthMeasurementStore.StoreError.invalidBaseline) {
      try await reopened.apply(deletion, for: .vo2Max, in: history, timeZone: .gmt) { _ in trend }
    }
    #expect(try await reopened.resumeCursor(for: .vo2Max) == initial.cursor)
    #expect(try await reopened.measurements(for: .vo2Max, in: history) == samples)
    let remaining = HealthTrend(readings: Array(days.dropLast()), baseline: nil)
    try await reopened.apply(deletion, for: .vo2Max, in: history, timeZone: .gmt) { _ in remaining }
    #expect(try await reopened.cursor(for: .vo2Max) == deletion.cursor)
    #expect(try await reopened.trend(for: .vo2Max) == remaining)
    #expect(try await reopened.measurements(for: .vo2Max, in: history) == Array(samples.dropFirst()))
  }

  @Test func `invalid samples or incompatible ranges preserve measurements and baseline together`() async throws {
    let store = HealthMeasurementStore(storage: .init(directory: directory.url))
    let metric = TodayHealthMetric.restingHeartRate
    let samples = measurements(metric)
    let range = try baseline(metric, value: 60)
    try await store.replace(samples, for: metric, in: interval, baseline: range)

    await #expect(throws: HealthMeasurementStore.StoreError.invalidMeasurement) {
      try await store.replace(samples + samples, for: metric, in: interval)
    }
    let incompatible = try baseline(.heartRateVariability, value: 65)
    await #expect(throws: HealthMeasurementStore.StoreError.invalidBaseline) {
      try await store.replace(
        measurements(metric, value: 65),
        for: metric,
        in: interval,
        baseline: incompatible
      )
    }
    #expect(try await store.measurements(for: metric, in: interval) == samples)
    #expect(try await store.baseline(for: metric) == range)
    try await store.replace([], for: metric, in: interval)
    #expect(try await store.baseline(for: metric) == nil)
    #expect(try await store.measurements(for: metric, in: interval).isEmpty)
  }

  @Test(arguments: zip([28, 14, 14, 7, 7, 10], [20, 9, 15, 4, 8, 10]))
  func `rejects invalid day counts and unsupported baseline windows`(length: Int, validDays: Int) throws {
    let window = try MeasurementWindow(metric: .restingHeartRate, interval: interval)
    let baseline = try PersonalHealthBaseline(
      range: #require(HealthBaselineRange(lowerBound: 50, median: 55, upperBound: 60)),
      history: DateInterval(start: today.addingTimeInterval(-Double(length) * 86400), end: today),
      timeZone: .gmt, calculatedAt: interval.end, validDays: validDays, sourceIdentifier: "test",
      deviceIdentifier: nil, recordingDuration: nil
    )
    #expect(throws: HealthMeasurementStore.StoreError.invalidBaseline) {
      try BaselineValidation.validate(baseline, for: window, measurementCount: 28)
    }
  }

  private func measurements(_ metric: TodayHealthMetric, value: Double = 60) -> [HealthMeasurement] {
    (1 ... 21).map { day in
      let date = today.addingTimeInterval(-Double(day) * 86400)
      return HealthMeasurement(
        metric: metric, healthKitUUID: UUID(), ordinal: 0, startDate: date.addingTimeInterval(-60), endDate: date,
        value: value, sourceIdentifier: "test", deviceIdentifier: nil
      )
    }
  }

  private func baseline(_ metric: TodayHealthMetric, value: Double) throws -> PersonalHealthBaseline {
    let hrv = metric == .heartRateVariability
    return try PersonalHealthBaseline(
      range: #require(HealthBaselineRange(lowerBound: value, median: value, upperBound: value)),
      history: DateInterval(start: interval.start, end: today), timeZone: .gmt, calculatedAt: interval.end,
      validDays: 21, sourceIdentifier: "test", deviceIdentifier: nil,
      recordingDuration: hrv ? 60 : nil
    )
  }
}
