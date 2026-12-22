@testable import AAGComponents
import AANModels
import Foundation
import Testing

@MainActor
struct HealthTrendChartTests {
  @Test(arguments: [7, 30], [
    HealthTrendChart.Metric.sleepDuration,
    .reading(.measurement(.restingHeartRate)),
    .reading(.sleepHeartRate),
    .reading(.measurement(.heartRateVariability)),
    .reading(.measurement(.bloodOxygen)),
    .reading(.measurement(.respiratoryRate)),
    .reading(.measurement(.heartRate)),
    .reading(.measurement(.vo2Max)),
  ])
  func `trend averages give recorded days equal weight and preserve units`(
    days: Int, metric: HealthTrendChart.Metric
  ) throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "America/Santiago"))
    // Midnight is skipped on the first date of the weekly window.
    let end = try #require(calendar.date(from: .init(year: 2026, month: 9, day: 13)))
    let start = try #require(calendar.date(byAdding: .day, value: -days, to: end))
    let interval = DateInterval(start: calendar.startOfDay(for: start), end: end)
    let last = calendar.startOfDay(for: end - 1)
    let missing = try #require(calendar.date(byAdding: .day, value: -1, to: last))
    let (values, expected): ([Double], Double) = switch metric {
    case .sleepDuration: ([6 * 3600 + 59, 8 * 3600 + 61], 7 * 3600 + 60)
    case .reading(.measurement(.bloodOxygen)): ([0.96, 0.98], 0.97)
    case .reading(.measurement(.heartRateVariability)): ([0, 51], 25.5)
    case .reading(.measurement(.respiratoryRate)): ([12.25, 15.5], 13.875)
    case .reading(.measurement(.vo2Max)): ([42.5, 43], 42.75)
    case .reading: ([55, 60], 57.5)
    }
    let readings = [
      DailyHealthValue(day: interval.start, value: values[0]),
      DailyHealthValue(day: last, value: values[1]),
    ]
    let chart = HealthTrendChart(
      metric: metric, title: "Trend", noReadingLabel: "No reading",
      readings: readings, interval: interval, calendar: calendar, defaultSummary: .periodAverage, baseline: nil
    )
    #expect(chart.summary(for: nil) == .periodAverage(value: expected, days: days))
    #expect(chart.summary(for: last) == .day(last, value: values[1]))
    #expect(chart.summary(for: missing) == .day(missing, value: nil))
  }

  @Test func `a baseline alone never supplies a period average`() throws {
    let range = try #require(HealthBaselineRange(lowerBound: 50, median: 55, upperBound: 60))
    let interval = DateInterval(start: Date(timeIntervalSince1970: 0), duration: 7 * 86400)
    let empty = HealthTrendChart(
      metric: .reading(.measurement(.restingHeartRate)), title: "Resting heart rate", noReadingLabel: "No reading",
      readings: [], interval: interval, calendar: .current, defaultSummary: .periodAverage,
      baseline: .init(range: range, medianLabel: "Median", usualRangeLabel: "Range")
    )
    #expect(empty.summary(for: nil) == nil)
  }

  @Test func `the sleep heart rate detail in Today defaults to the latest night`() {
    let interval = DateInterval(start: Date(timeIntervalSince1970: 0), duration: 7 * 86400)
    let day = interval.start.addingTimeInterval(86400)
    let heartRate = HealthTrendChart(
      metric: .reading(.sleepHeartRate), title: "Sleep heart rate", noReadingLabel: "No reading",
      readings: [.init(day: interval.start, value: 55), .init(day: day, value: 60)],
      interval: interval, calendar: .current, defaultSummary: .latest, baseline: nil
    )
    #expect(heartRate.summary(for: nil) == .day(day, value: 60))
  }

  @Test func `cardio fitness detail shows a single older estimate and preserves gaps`() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(secondsFromGMT: 0))
    let interval = DateInterval(start: Date(timeIntervalSince1970: 0), duration: 90 * 86400)
    let day = interval.start.addingTimeInterval(86400)
    let chart = HealthTrendChart(
      metric: .reading(.measurement(.vo2Max)), title: "Cardio Fitness", noReadingLabel: "No reading",
      readings: [.init(day: day, value: 42.6)], interval: interval, calendar: calendar,
      defaultSummary: .latest, baseline: nil
    )
    #expect(chart.summary(for: nil) == .day(day, value: 42.6))
    #expect(chart.summary(for: interval.end - 86400) == .day(interval.end - 86400, value: nil))
  }
}
