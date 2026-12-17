@testable import AACUseCases
import AAJServices
@testable import AAMStorages
import AANModels
import Dependencies
import Foundation
import Testing

struct ReadTodayHealthTests {
  @Test(arguments: TodayHealthMetric.allCases)
  func `a local read never starts a sync or bypasses foreground verification`(metric: TodayHealthMetric) async throws {
    // An unusable store makes an accidental sync observable before it can contact HealthKit.
    let file = URL.temporaryDirectory.appending(path: UUID().uuidString)
    try Data().write(to: file)
    defer { #expect(throws: Never.self) { try FileManager.default.removeItem(at: file) } }
    let store = HealthMeasurementStore(storage: .init(directory: file))
    try await withDependencies {
      $0.healthMeasurementRepository = HealthMeasurementRepository(store: store)
    } operation: {
      let history = try #require(ReadDailyHealthTrend(now: .now, calendar: .current))
      let expected = history.readToday(metric, from: []).reading
      #expect(try await history.readToday(metric).result.reading == expected)
      await #expect(throws: CocoaError.self) {
        _ = try await SynchronizeMeasurementHistory()(metric, trend: history)
      }
      #expect(try await history.readToday(metric).result.reading == expected)
    }
  }

  @Test(arguments: TodayHealthMetric.allCases)
  func `an empty delta reuses a card only while its contributing samples remain in range`(
    metric: TodayHealthMetric
  ) throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    let now = try Date("2026-12-17T08:00:00Z", strategy: .iso8601)
    let boundary = now.addingTimeInterval(3600)
    let oldest = try #require(calendar.date(byAdding: .day, value: -7, to: boundary))
    let today = try #require(ReadTodayHealth(now: now, calendar: calendar))
    let latest = now.addingTimeInterval(-60)
    // A heart rate bucket can expire even when the most recent reading is unchanged.
    let dates = switch metric {
    case .heartRate: [latest, oldest]
    case .respiratoryRate: [latest]
    case .bloodOxygen, .restingHeartRate, .heartRateVariability: [oldest]
    }
    let samples = dates.map { date in
      HealthMeasurement(
        metric: metric, healthKitUUID: UUID(), ordinal: 0, startDate: date.addingTimeInterval(-60), endDate: date,
        value: metric == .bloodOxygen ? 0.98 : 60, sourceIdentifier: "test", deviceIdentifier: nil
      )
    }
    let result = today(metric, from: samples)
    let revision = UUID()
    let card = HealthRefreshState.Measurement(
      reading: result.reading, revision: revision, firstExpiringSample: result.firstExpiringSample
    )
    let live = HealthRefreshState(
      day: calendar.startOfDay(for: now), timeZone: calendar.timeZone, measurements: [metric: card]
    )
    let atBoundary = HealthRefreshPlan(request: .automatic, previous: live, now: boundary, calendar: calendar)
    #expect(atBoundary.reusableReading(for: metric, revision: revision)?.reading == result.reading)
    let later = boundary.addingTimeInterval(1)
    let plan = HealthRefreshPlan(request: .automatic, previous: live, now: later, calendar: calendar)
    let next = try #require(ReadTodayHealth(now: later, calendar: calendar))
    let recomputed = next(metric, from: samples).reading
    if metric == .respiratoryRate {
      #expect(plan.reusableReading(for: metric, revision: revision)?.reading == recomputed)
    } else {
      #expect(plan.reusableReading(for: metric, revision: revision) == nil)
      #expect(result.reading != recomputed)
    }
  }
}
