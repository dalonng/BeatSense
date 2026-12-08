@testable import AAMStorages
import AANModels
import Foundation
import SwiftData
import Testing

struct HealthDataStoreMigrationTests {
  private let storeDirectory = TemporaryStoreDirectory()

  @Test func `a sleep-only database keeps its summaries when measurement storage is added`() async throws {
    let directory = storeDirectory.url
    let wakeTime = try Date("2026-01-02T07:00:00Z", strategy: .iso8601)
    let sleep = SleepSummary(
      startDate: wakeTime.addingTimeInterval(-8 * 3600), endDate: wakeTime,
      stageDurations: [.awake: 120, .rem: 1800, .core: 14400, .deep: 3600]
    )
    do {
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      let schema = Schema(versionedSchema: HealthDataSchemaV1.self)
      let configuration = ModelConfiguration(
        schema: schema, url: directory.appending(path: "SleepSummaries.store"), cloudKitDatabase: .none
      )
      let container = try ModelContainer(for: schema, configurations: configuration)
      let context = ModelContext(container)
      context.insert(HealthDataSchemaV1.Record(wakeDay: "2026-01-02", summary: sleep))
      try context.save()
    }

    let interval = DateInterval(start: wakeTime, duration: 3600)
    let reading = HealthMeasurement(
      metric: .heartRate, healthKitUUID: UUID(), ordinal: 0, startDate: wakeTime, endDate: wakeTime,
      value: 68, sourceIdentifier: "test", deviceIdentifier: nil
    )
    do {
      let upgraded = HealthDataStore(directory: directory)
      #expect(try await upgraded.summary(forWakeDayContaining: wakeTime, timeZone: .gmt) == sleep)
      try await upgraded.replaceMeasurements([reading], for: .heartRate, in: interval)
    }

    let reopened = HealthDataStore(directory: directory)
    #expect(try await reopened.summary(forWakeDayContaining: wakeTime, timeZone: .gmt) == sleep)
    #expect(try await reopened.measurements(for: .heartRate, in: interval) == [reading])
  }
}
