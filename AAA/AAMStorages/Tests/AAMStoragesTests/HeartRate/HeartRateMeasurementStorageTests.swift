@testable import AAMStorages
import AANModels
import Foundation
import Testing

struct HeartRateMeasurementStorageTests {
  private let directory = TemporaryStoreDirectory()
  private let window = DateInterval(start: Date(timeIntervalSinceReferenceDate: 1000), duration: 60)

  @Test func `cardiac measurements do not count as sleep summaries`() async throws {
    let store = HealthDataStore(directory: directory.url)
    for metric in [TodayHealthMetric.heartRate, .heartRateVariability] {
      try await store.replaceMeasurements([sample(metric, at: window.start)], for: metric, in: window)
    }
    #expect(try await store.sleepSummaryCount() == 0)
  }

  @Test(arguments: [TodayHealthMetric.heartRate, .heartRateVariability])
  func `reopening preserves original measurements in deterministic order`(metric: TodayHealthMetric) async throws {
    let firstID = try #require(UUID(uuidString: "00000000-0000-4000-8000-000000000001"))
    let secondID = try #require(UUID(uuidString: "00000000-0000-4000-8000-000000000002"))
    let tie = window.start.addingTimeInterval(10.5)
    let first = sample(metric, at: tie, id: firstID, ordinal: 2, value: 72.25, device: nil)
    let second = sample(metric, at: tie, id: firstID, ordinal: 10, value: 71)
    let third = sample(metric, at: tie, id: secondID, value: 73)
    let oldest = sample(metric, at: window.start, duration: 5, source: "other.source")
    let newest = sample(metric, at: window.end.addingTimeInterval(-0.25), duration: 8.5)

    do {
      let store = HealthDataStore(directory: directory.url)
      try await store.replaceMeasurements([oldest, third, newest, second, first], for: metric, in: window)
    }
    let reopened = HealthDataStore(directory: directory.url)
    #expect(try await reopened.measurements(for: metric, in: window) == [newest, first, second, third, oldest])
    let beforeTie = DateInterval(start: window.start, end: tie)
    #expect(try await reopened.measurements(for: metric, in: beforeTie) == [oldest])
  }

  @Test func `replacement and clearing affect only the selected metric and half-open window`() async throws {
    let store = HealthDataStore(directory: directory.url)
    let previous = sample(.heartRate, at: window.start.addingTimeInterval(-1))
    let first = sample(.heartRate, at: window.start)
    let removed = sample(.heartRate, at: window.end.addingTimeInterval(-1))
    let following = sample(.heartRate, at: window.end)
    let hrv = sample(.heartRateVariability, at: window.start, id: first.healthKitUUID, value: 0)
    let full = DateInterval(start: previous.endDate, end: following.endDate.addingTimeInterval(1))
    try await store.replaceMeasurements([previous, first, removed, following], for: .heartRate, in: full)
    try await store.replaceMeasurements([hrv], for: .heartRateVariability, in: window)

    let corrected = sample(.heartRate, at: first.endDate, id: first.healthKitUUID, value: 85)
    for _ in 0 ..< 2 {
      try await store.replaceMeasurements([corrected], for: .heartRate, in: window)
    }
    #expect(try await store.measurements(for: .heartRate, in: full) == [following, corrected, previous])
    try await store.replaceMeasurements([], for: .heartRate, in: window)
    #expect(try await store.measurements(for: .heartRate, in: full) == [following, previous])
    #expect(try await store.measurements(for: .heartRateVariability, in: full) == [hrv])
  }

  @Test func `invalid batches and cancelled replacements preserve the prior window`() async throws {
    let store = HealthDataStore(directory: directory.url)
    let original = sample(.heartRate, at: window.start)
    try await store.replaceMeasurements([original], for: .heartRate, in: window)
    let time = window.start.addingTimeInterval(3)
    let fresh = sample(.heartRate, at: time, ordinal: 1)
    let duplicate = sample(.heartRate, at: time.addingTimeInterval(1), id: fresh.healthKitUUID, ordinal: 1)
    for invalid in [
      duplicate,
      sample(.heartRate, at: time, value: .nan),
      sample(.heartRate, at: time, value: 0),
      sample(.heartRate, at: time, duration: -1),
      sample(.heartRate, at: time, ordinal: -1),
      sample(.heartRate, at: window.end),
      sample(.heartRateVariability, at: time),
    ] {
      await #expect(throws: HealthDataStore.StoreError.invalidMeasurement) {
        try await store.replaceMeasurements([fresh, invalid], for: .heartRate, in: window)
      }
    }
    await #expect(throws: HealthDataStore.StoreError.invalidMeasurement) {
      try await store.replaceMeasurements(
        [sample(.heartRateVariability, at: time, value: -1)], for: .heartRateVariability, in: window
      )
    }
    await withTaskGroup(of: Void.self) { group in
      group.cancelAll()
      group.addTask {
        await #expect(throws: CancellationError.self) {
          try await store.replaceMeasurements([], for: .heartRate, in: window)
        }
      }
    }
    let reopened = HealthDataStore(directory: directory.url)
    #expect(try await reopened.measurements(for: .heartRate, in: window) == [original])
  }

  @Test func `other measurement types are rejected even for an empty window replacement`() async {
    let store = HealthDataStore(directory: directory.url)
    for metric in [TodayHealthMetric.restingHeartRate, .bloodOxygen, .respiratoryRate] {
      await #expect(throws: HealthDataStore.StoreError.unsupportedMetric) {
        try await store.replaceMeasurements([], for: metric, in: window)
      }
      await #expect(throws: HealthDataStore.StoreError.unsupportedMetric) {
        try await store.measurements(for: metric, in: window)
      }
    }
  }

  @Test func `a non-finite interval is rejected before a read or replacement`() async {
    let store = HealthDataStore(directory: directory.url)
    let unbounded = DateInterval(start: window.start, duration: .infinity)
    await #expect(throws: HealthDataStore.StoreError.invalidInterval) {
      try await store.measurements(for: .heartRate, in: unbounded)
    }
    await #expect(throws: HealthDataStore.StoreError.invalidInterval) {
      try await store.replaceMeasurements([], for: .heartRate, in: unbounded)
    }
  }

  private func sample(
    _ metric: TodayHealthMetric, at end: Date, id: UUID = UUID(), ordinal: Int = 0,
    value: Double = 70, duration: TimeInterval = 0, source: String = "test.source", device: String? = "test.device"
  ) -> HealthMeasurement {
    HealthMeasurement(
      metric: metric, healthKitUUID: id, ordinal: ordinal, startDate: end.addingTimeInterval(-duration),
      endDate: end, value: value, sourceIdentifier: source, deviceIdentifier: device
    )
  }
}
