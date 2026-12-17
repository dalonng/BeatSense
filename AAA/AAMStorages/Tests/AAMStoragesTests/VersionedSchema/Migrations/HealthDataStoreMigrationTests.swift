@testable import AAMStorages
import AANModels
import Foundation
import SwiftData
import Testing

struct HealthDataStoreMigrationTests {
  private let storeDirectory = TemporaryStoreDirectory()

  @Test(arguments: [1, 2, 3, 4, 5, 6])
  func `upgrading to V7 preserves sleep and existing cursors`(version: Int) async throws {
    let directory = storeDirectory.url
    let wakeTime = try Date("2026-01-02T07:00:00Z", strategy: .iso8601)
    let sleep = SleepSummary(
      startDate: wakeTime.addingTimeInterval(-8 * 3600), endDate: wakeTime,
      stageDurations: [.awake: 120, .rem: 1800, .core: 14400, .deep: 3600]
    )
    let interval = DateInterval(start: wakeTime, duration: 3600)
    let reading = HealthMeasurement(
      metric: .heartRate, healthKitUUID: UUID(), ordinal: 0, startDate: wakeTime, endDate: wakeTime,
      value: 68, sourceIdentifier: "test", deviceIdentifier: nil
    )
    try seed(version: version, sleep: sleep, reading: reading)

    do {
      let upgraded = HealthDataStore(directory: directory)
      let summaries = SleepSummaryStore(storage: upgraded)
      let previewCount = try await upgraded.open().read { context in
        try context.fetchCount(FetchDescriptor<HealthDataSchemaV5.TodaySnapshot>())
      }
      #expect(previewCount == 0)
      let expectedAnchor: Data? = version == 6 ? Data([6]) : nil
      #expect(try await summaries.cursor()?.query.anchor == expectedAnchor)
      #expect(try await summaries.session(forWakeDayContaining: wakeTime, timeZone: .gmt) == nil)
      #expect(try await summaries.needsSession(forWakeDayContaining: wakeTime, timeZone: .gmt))
      let store = HealthMeasurementStore(storage: upgraded)
      #expect(try await summaries.summary(forWakeDayContaining: wakeTime, timeZone: .gmt) == sleep)
      if version >= 2 {
        #expect(try await store.measurements(for: .heartRate, in: interval) == [reading])
      } else {
        try await store.replace([reading], for: .heartRate, in: interval)
      }
      #expect(try await store.cursor(for: .heartRate) == nil)
      #expect(try await store.trend(for: .heartRate).readings.isEmpty)
      #expect(try await store.baseline(for: .restingHeartRate) == nil)
    }

    let reopened = HealthDataStore(directory: directory)
    #expect(try await SleepSummaryStore(storage: reopened)
      .summary(forWakeDayContaining: wakeTime, timeZone: .gmt) == sleep)
    #expect(try await HealthMeasurementStore(storage: reopened)
      .measurements(for: .heartRate, in: interval) == [reading])
  }

  private func seed(version: Int, sleep: SleepSummary, reading: HealthMeasurement) throws {
    let directory = storeDirectory.url
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let schema = switch version {
    case 1: Schema(versionedSchema: HealthDataSchemaV1.self)
    case 2: Schema(versionedSchema: HealthDataSchemaV2.self)
    case 3: Schema(versionedSchema: HealthDataSchemaV3.self)
    case 4: Schema(versionedSchema: HealthDataSchemaV4.self)
    case 5: Schema(versionedSchema: HealthDataSchemaV5.self)
    default: Schema(versionedSchema: HealthDataSchemaV6.self)
    }
    let configuration = ModelConfiguration(
      schema: schema, url: directory.appending(path: "SleepSummaries.store"), cloudKitDatabase: .none
    )
    let container = try ModelContainer(for: schema, configurations: configuration)
    let context = ModelContext(container)
    context.insert(HealthDataSchemaV1.Record(wakeDay: "2026-01-02", summary: sleep))
    if version >= 2 {
      context.insert(HealthDataSchemaV2.CardiacMeasurement(reading))
    }
    if version == 5 {
      context.insert(HealthDataSchemaV5.TodaySnapshot(
        asOf: sleep.endDate, timeZone: .gmt, readings: Data([1]), includeSleep: true
      ))
    }
    if version == 6 {
      let query = HealthMeasurementCursor(
        anchor: Data([6]), predicateStart: sleep.startDate,
        window: DateInterval(start: sleep.startDate, end: sleep.endDate)
      )
      try context.insert(HealthDataSchemaV6.SleepCursor(
        cursor: query, timeZone: .gmt, sampleDays: PropertyListEncoder().encode([UUID: Date]())
      ))
    }
    try context.save()
  }
}
