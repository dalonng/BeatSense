@testable import AAKHealthKit
import AANModels
import Foundation
import HealthKit
import Testing

struct AppleHealthLongevityTests {
  private let start = Date(timeIntervalSinceReferenceDate: 100)

  @Test func `only reported categories with a matching reference table yield a cohort`() {
    #expect(HealthKitDataSource.referenceSex(for: .male) == .male)
    #expect(HealthKitDataSource.referenceSex(for: .female) == .female)
    #expect(HealthKitDataSource.referenceSex(for: .other) == nil)
    #expect(HealthKitDataSource.referenceSex(for: .notSet) == nil)
  }

  @Test func `effort uses METs and clips the same observation to consecutive visible pages`() async throws {
    let store = HKHealthStore()
    let first = DateInterval(start: start, duration: 60)
    let second = DateInterval(start: first.end, duration: 60)
    let unit = HKUnit.kilocalorie().unitDivided(by: .gramUnit(with: .kilo)).unitDivided(by: .minute())
    let sample = HKQuantitySample(
      type: HKQuantityType(.physicalEffort), quantity: HKQuantity(unit: unit, doubleValue: 0.1),
      start: start.addingTimeInterval(-60), end: first.end.addingTimeInterval(30)
    )
    let preceding = try await HealthKitDataSource.physicalEffort(samples: [sample], in: first, store: store)
    let following = try await HealthKitDataSource.physicalEffort(samples: [sample], in: second, store: store)
    #expect(preceding.map(\.interval) == [first])
    #expect(following.map(\.interval) == [DateInterval(start: first.end, duration: 30)])
    for entry in preceding + following {
      #expect(abs(entry.mets - 6.0) < 0.000001)
    }
  }

  @Test func `effort ignores zero length observations and records touching the window`() async throws {
    let interval = DateInterval(start: start, duration: 60)
    let samples = [
      DateInterval(start: start.addingTimeInterval(-30), end: start),
      DateInterval(start: start.addingTimeInterval(30), duration: 0),
      DateInterval(start: interval.end, duration: 30),
    ].map { dates in
      HKQuantitySample(
        type: HKQuantityType(.physicalEffort),
        quantity: HKQuantity(unit: HKUnit(from: "kcal/kg.hr"), doubleValue: 4),
        start: dates.start, end: dates.end
      )
    }
    let result = try await HealthKitDataSource.physicalEffort(samples: samples, in: interval, store: HKHealthStore())
    #expect(result.isEmpty)
  }

  @Test func `a changed quantity belongs to its local end day and only adjacent days are read together`() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "America/Los_Angeles"))
    let days = try (6 ... 11).map { day in
      try #require(calendar.date(from: .init(year: 2026, month: 3, day: day)))
    }
    let readings = [days[2], days[1] + 30, days[2] + 60, days[4]].map { end in
      HealthMeasurement(
        metric: .restingHeartRate, healthKitUUID: UUID(), ordinal: 0, startDate: end - 90, endDate: end,
        value: 60, sourceIdentifier: "watch", deviceIdentifier: nil
      )
    }
    let batch = HealthKitDataSource.MeasurementBatch(
      changes: .init(
        scope: .incremental(replacedParents: Set(readings.map(\.healthKitUUID))), measurements: readings, cursor: nil
      ),
      hasDeletions: false
    )
    let scope = batch.longevityScope(calendar: calendar)
    #expect(scope == .incremental(days: [days[1], days[2], days[4]]))
    guard case let .incremental(changed) = scope else {
      return
    }
    let interval = DateInterval(start: days[0], end: days[5] - 180)
    #expect(try HealthKitDataSource.dailyIntervals(for: changed, in: interval, calendar: calendar) == [
      DateInterval(start: days[1], end: days[3]), DateInterval(start: days[4], end: interval.end),
    ])
  }

  @Test func `only a deletion requires replay when an incremental page has no visible measurements`() {
    typealias Batch = HealthKitDataSource.MeasurementBatch
    for parents in [Set<UUID>(), Set([UUID()])] {
      let changes = HealthMeasurementChanges(
        scope: .incremental(replacedParents: parents),
        measurements: [],
        cursor: nil
      )
      let unchanged = Batch(changes: changes, hasDeletions: false)
      #expect(unchanged.longevityScope(calendar: .current) == .incremental(days: []))
      let deleted = Batch(changes: changes, hasDeletions: true)
      #expect(deleted.longevityScope(calendar: .current) == .fullWindow)
    }
    #expect(Batch.empty.longevityScope(calendar: .current) == .fullWindow)
    #expect(Batch.empty.changes.cursor == nil)
  }

  @Test func `unsupported metrics and other sleep time zones cannot preview cache entries`() async throws {
    let client = AppleHealthClient()
    let interval = DateInterval(start: start, duration: 60)
    let query = HealthMeasurementCursor(anchor: Data(), predicateStart: start, window: interval)
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    let sleep = try SleepHistoryCursor(
      query: query,
      timeZone: #require(TimeZone(identifier: "Asia/Tokyo")),
      sampleDays: [:]
    )
    #expect(try await !client.canPreviewLongevitySleep(in: interval, calendar: calendar, since: sleep))
    #expect(try await !client.canPreviewLongevityMeasurements(for: .heartRate, in: interval, since: query))
    await #expect(throws: AppleHealthError.queryFailed) {
      try await client.longevityMeasurementChanges(for: .heartRate, in: interval, calendar: calendar, since: nil)
    }
  }

  @Test func `cancelled longevity requests stop before querying or registering observers`() async {
    await withTaskGroup(of: Void.self) { group in
      group.cancelAll()
      group.addTask {
        let client = AppleHealthClient()
        let interval = DateInterval(start: start, duration: 60)
        await #expect(throws: CancellationError.self) { try await client.referenceSex() }
        let cursor = HealthMeasurementCursor(anchor: Data(), predicateStart: start, window: interval)
        await #expect(throws: CancellationError.self) {
          try await client.canPreviewPhysicalEffort(in: interval, since: cursor)
        }
        await #expect(throws: CancellationError.self) {
          try await client.physicalEffortChanges(in: interval, calendar: .current, since: cursor)
        }
        let sleep = SleepHistoryCursor(query: cursor, timeZone: .current, sampleDays: [:])
        await #expect(throws: CancellationError.self) {
          try await client.canPreviewLongevitySleep(in: interval, calendar: .current, since: sleep)
        }
        await #expect(throws: CancellationError.self) {
          try await client.canPreviewLongevityMeasurements(for: .vo2Max, in: interval, since: cursor)
        }
        await #expect(throws: CancellationError.self) {
          try await client.longevityMeasurementChanges(for: .vo2Max, in: interval, calendar: .current, since: cursor)
        }
        await #expect(throws: CancellationError.self) { try await client.observePhysicalEffort {} }
      }
    }
  }
}
