@testable import AACUseCases
@testable import AAMStorages
import AANModels
import Foundation
import Testing

struct HealthBaselinePersistenceTests {
  @Test(arguments: [TodayHealthMetric.restingHeartRate, .heartRateVariability])
  func `both screens use the same saved baseline and remove it after a historical deletion`(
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

    let result = today(metric, from: samples)
    let baseline = try #require(result.baseline)
    #expect(baseline.range.median == 61)
    #expect(baseline.history.end == calendar.startOfDay(for: now))
    #expect(baseline.history.duration == 28 * 86400 - 3600)
    do {
      let store = HealthMeasurementStore(storage: .init(directory: directory))
      let batch = HealthMeasurementChanges(scope: .fullWindow, measurements: samples, cursor: nil)
      try await store.apply(batch, for: metric, in: trends.queryInterval, timeZone: calendar.timeZone) {
        trends(metric, from: $0)
      }
    }

    let reopened = HealthMeasurementStore(storage: .init(directory: directory))
    let saved = try await reopened.measurements(for: metric, in: trends.queryInterval)
    #expect(saved == samples)
    #expect(try await reopened.baseline(for: metric) == baseline)
    #expect(try await reopened.trend(for: metric) == trends(metric, from: saved))
    let deleted = try #require(saved.last)
    let change = HealthMeasurementChanges(
      scope: .incremental(replacedParents: [deleted.healthKitUUID]), measurements: [], cursor: nil
    )
    try await reopened.apply(change, for: metric, in: trends.queryInterval, timeZone: calendar.timeZone) {
      trends(metric, from: $0)
    }
    #expect(try await reopened.trend(for: metric) == trends(metric, from: Array(saved.dropLast())))
    #expect(try await reopened.baseline(for: metric) == nil)
  }
}
