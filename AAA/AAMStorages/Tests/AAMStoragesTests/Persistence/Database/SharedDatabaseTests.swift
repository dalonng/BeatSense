@testable import AAMStorages
import AANModels
import Foundation
import Testing

struct SharedDatabaseTests {
  private let directory = TemporaryStoreDirectory()
  private let wake = Date(timeIntervalSinceReferenceDate: 7 * 3600)

  @Test func `concurrent first writes across stores share a database and keep their own records`() async throws {
    let storage = HealthDataStore(directory: directory.url)
    let sleep = SleepSummaryStore(storage: storage)
    let measurements = HealthMeasurementStore(storage: storage)
    let window = DateInterval(start: wake, duration: 60)
    let summary = SleepSummary(
      startDate: wake.addingTimeInterval(-3600), endDate: wake, stageDurations: [.core: 3600]
    )

    try await withThrowingTaskGroup(of: Void.self) { group in
      group.addTask { try await sleep.save(summary, timeZone: .gmt) }
      for metric in TodayHealthMetric.allCases {
        let sample = sample(metric)
        group.addTask { try await measurements.replace([sample], for: metric, in: window) }
      }
      try await group.waitForAll()
    }

    #expect(try await sleep.count() == 1)
    try await sleep.replace([], from: wake, through: wake, timeZone: .gmt)
    let reopened = HealthDataStore(directory: directory.url)
    let savedSleep = SleepSummaryStore(storage: reopened)
    let savedMeasurements = HealthMeasurementStore(storage: reopened)
    #expect(try await savedSleep.count() == 0)
    for metric in TodayHealthMetric.allCases {
      #expect(try await savedMeasurements.measurements(for: metric, in: window).count == 1)
    }
  }

  @Test func `a failed transaction cannot leak into the next domain commit`() async throws {
    let storage = HealthDataStore(directory: directory.url)
    let sleep = SleepSummaryStore(storage: storage)
    let measurements = HealthMeasurementStore(storage: storage)
    let window = DateInterval(start: wake, duration: 60)
    let reading = sample(.heartRate)
    try await measurements.replace([reading], for: .heartRate, in: window)
    let selection = try MeasurementWindow(metric: .heartRate, interval: window)
    let database = try await storage.open()
    await #expect(throws: CancellationError.self) {
      try await database.commit { context in
        let changes = HealthMeasurementChanges(scope: .fullWindow, measurements: [], cursor: nil)
        _ = try MeasurementReconciliation.apply(
          changes,
          in: selection,
          projectingFrom: selection.interval.start,
          context: context
        )
        throw CancellationError()
      }
    }

    let summary = SleepSummary(
      startDate: wake.addingTimeInterval(-3600), endDate: wake, stageDurations: [.core: 3600]
    )
    try await sleep.save(summary, timeZone: .gmt)
    let reopened = HealthDataStore(directory: directory.url)
    let saved = HealthMeasurementStore(storage: reopened)
    #expect(try await saved.measurements(for: .heartRate, in: window) == [reading])
    #expect(try await SleepSummaryStore(storage: reopened).count() == 1)
  }

  private func sample(_ metric: TodayHealthMetric) -> HealthMeasurement {
    HealthMeasurement(
      metric: metric, healthKitUUID: UUID(), ordinal: 0, startDate: wake, endDate: wake,
      value: metric == .bloodOxygen ? 0.98 : 60, sourceIdentifier: "test", deviceIdentifier: nil
    )
  }
}
