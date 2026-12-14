@testable import AAMStorages
import AANModels
import Foundation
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
    try await reopened.replace([], for: .heartRate, in: interval)
    #expect(try await reopened.baseline(for: metric) == updated)
    try await reopened.replace(Array(samples.dropFirst()), for: metric, in: interval)
    #expect(try await reopened.baseline(for: metric) == nil)
    #expect(try await reopened.measurements(for: metric, in: interval).count == 20)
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
      period: hrv ? 0 : nil, recordingDuration: hrv ? 60 : nil
    )
  }
}
