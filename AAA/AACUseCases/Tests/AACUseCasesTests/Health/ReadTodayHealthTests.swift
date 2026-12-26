@testable import AACUseCases
import AAJServices
@testable import AAMStorages
import AANModels
import Dependencies
import Foundation
import Testing

struct ReadTodayHealthTests {
  private func restingSample(
    _ age: Int, before now: Date, source: String = "watch", model: String? = "A"
  ) -> HealthMeasurement {
    let end = now.addingTimeInterval(-Double(age) * 86400 - 60)
    return HealthMeasurement(
      metric: .restingHeartRate, healthKitUUID: UUID(), ordinal: 0, startDate: end, endDate: end,
      value: 60, sourceIdentifier: source, deviceIdentifier: model
    )
  }

  @Test func `five trend days including today qualify for a weekly baseline only after midnight`() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    let now = try Date("2026-12-17T12:00:00Z", strategy: .iso8601)
    let trends = try #require(ReadDailyHealthTrend(now: now, calendar: calendar))
    let samples = [0, 1, 3, 5, 6].map { restingSample($0, before: now) }
    let chart = trends(.restingHeartRate, from: samples)
    #expect(chart.readings.count == 5)
    #expect(chart.baseline == nil)
    let current = trends.readToday.restingHeartRate(from: samples)
    #expect(current.assessment.status == .building)
    let week = try #require(ReadHealthStorageOverview.coverage(for: samples, today: trends.readToday).first)
    #expect(week.modelDays == 4)

    let next = try #require(ReadTodayHealth(now: trends.interval.end, calendar: calendar))
    let tomorrow = next.restingHeartRate(from: samples)
    #expect(tomorrow.baseline?.window == .oneWeek)
    #expect(tomorrow.baseline?.validDays == 5)
    #expect(tomorrow.assessment.status == .noCurrentReading)
  }

  @Test func `resting diagnostics count completed days at each filter using the Today reference`() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    let now = try Date("2026-12-17T12:00:00Z", strategy: .iso8601)
    let today = try #require(ReadTodayHealth(now: now, calendar: calendar))
    #expect(ReadHealthStorageOverview.coverage(for: [], today: today).isEmpty)
    let readings = [0, 1, 1, 5, 6, 7, 14, 28, 29].map { restingSample($0, before: now) } + [
      restingSample(2, before: now, source: "other"),
      restingSample(3, before: now, model: nil),
      restingSample(4, before: now, model: "B"),
    ]
    let coverage = ReadHealthStorageOverview.coverage(for: readings, today: today)
    #expect(coverage.map(\.window) == [.oneWeek, .twoWeeks, .fourWeeks])
    #expect(coverage.map(\.readingDays) == [7, 8, 9])
    #expect(coverage.map(\.sourceDays) == [6, 7, 8])
    #expect(coverage.map(\.modelDays) == [4, 5, 6])
    #expect(today(.restingHeartRate, from: readings).baseline == nil)

    let qualified = readings + [restingSample(2, before: now)]
    let week = try #require(ReadHealthStorageOverview.coverage(for: qualified, today: today).first)
    #expect(week.readingDays == 7)
    #expect(week.modelDays == 5)
    #expect(today(.restingHeartRate, from: qualified).baseline?.validDays == week.modelDays)
  }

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
    case .bloodOxygen, .restingHeartRate, .heartRateVariability, .vo2Max: [oldest]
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
      context: .init(now: now, calendar: calendar), measurements: [metric: card]
    )
    let atBoundary = HealthRefreshPlan(
      request: .automatic,
      previous: live,
      context: .init(now: boundary, calendar: calendar)
    )
    #expect(atBoundary.reusableReading(for: metric, revision: revision)?.reading == result.reading)
    let later = boundary.addingTimeInterval(1)
    let plan = HealthRefreshPlan(request: .automatic, previous: live, context: .init(now: later, calendar: calendar))
    let next = try #require(ReadTodayHealth(now: later, calendar: calendar))
    let recomputed = next(metric, from: samples).reading
    if metric == .respiratoryRate || metric == .vo2Max {
      #expect(plan.reusableReading(for: metric, revision: revision)?.reading == recomputed)
    } else {
      #expect(plan.reusableReading(for: metric, revision: revision) == nil)
      #expect(result.reading != recomputed)
    }
  }
}
