@testable import AACUseCases
import AANModels
import Foundation
import Testing

struct RefreshHealthTrendsTests {
  @Test func `queries 30 civil days across midnight DST up to the current instant`() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "America/Santiago"))
    let first = try Date("2026-08-08T04:00:00Z", strategy: .iso8601)
    let now = try Date("2026-09-06T15:00:00Z", strategy: .iso8601)
    let tomorrow = try Date("2026-09-07T03:00:00Z", strategy: .iso8601)
    let projection = try #require(ReadDailyHealthTrend(now: now, calendar: calendar))

    let readings = (0 ..< 600).map { index in
      measurement(
        .heartRate, value: index.isMultiple(of: 2) ? 60 : 100, date: first.addingTimeInterval(Double(index))
      )
    }
    let days = projection(.heartRate, from: readings.reversed()).readings

    #expect(projection.queryInterval == DateInterval(start: first, end: now))
    #expect(projection.interval.start == first)
    #expect(projection.interval.end == tomorrow)
    #expect(calendar.dateComponents([.day], from: first, to: tomorrow).day == 30)
    let day = try #require(days.first)
    #expect(days.count == 1)
    #expect(day.day == first)
    #expect(abs(day.value - 80) < 0.000001)
  }

  @Test func `filters to comparable sleep recordings across all wake days`() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    let now = try Date("2026-09-06T12:00:00Z", strategy: .iso8601)
    let today = calendar.startOfDay(for: now)
    let yesterday = try #require(calendar.date(byAdding: .day, value: -1, to: today))
    let metric = TodayHealthMetric.heartRateVariability
    let projection = try #require(ReadDailyHealthTrend(now: now, calendar: calendar))
    let readings = [
      measurement(metric, value: 40, date: today.addingTimeInterval(10 * 3600), duration: 60),
      measurement(metric, value: 60, date: today.addingTimeInterval(11 * 3600), duration: 60),
      measurement(metric, value: 150, date: today.addingTimeInterval(10 * 3600), duration: 60, source: "phone"),
      measurement(metric, value: 150, date: today.addingTimeInterval(10 * 3600), duration: 60, device: "phone"),
      measurement(metric, value: 150, date: today.addingTimeInterval(10 * 3600), duration: 15),
      measurement(metric, value: 150, date: today.addingTimeInterval(9 * 3600), duration: 60),
      measurement(metric, value: 20, date: yesterday.addingTimeInterval(20 * 3600), duration: 60),
      measurement(metric, value: 40, date: yesterday.addingTimeInterval(21 * 3600), duration: 60),
    ]

    let sleep = [
      yesterday: [DateInterval(start: yesterday.addingTimeInterval(19 * 3600), duration: 3 * 3600)],
      today: [DateInterval(start: today.addingTimeInterval(9 * 3600), duration: 3 * 3600)],
    ]
    #expect(projection(metric, from: readings, asleepByWakeDay: sleep).readings == [
      DailyHealthValue(day: yesterday, value: 30),
      DailyHealthValue(day: today, value: 50),
    ])
  }

  @Test func `uses the latest daily reading and leaves days without samples empty`() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    let now = try Date("2026-09-06T12:00:00Z", strategy: .iso8601)
    let older = try #require(calendar.date(byAdding: .day, value: -2, to: now))
    let projection = try #require(ReadDailyHealthTrend(now: now, calendar: calendar))
    let oxygen = TodayHealthMetric.bloodOxygen
    let readings = [
      measurement(oxygen, value: 0.98, date: now.addingTimeInterval(-1)),
      measurement(oxygen, value: 0.97, date: now.addingTimeInterval(-2)),
      measurement(oxygen, value: 0.96, date: older),
    ]

    let result = projection(oxygen, from: readings)
    #expect(result.readings == [
      DailyHealthValue(day: calendar.startOfDay(for: older), value: 0.96),
      DailyHealthValue(day: calendar.startOfDay(for: now), value: 0.98),
    ])
    #expect(result.baseline == nil)
    #expect(projection(.respiratoryRate, from: []).readings.isEmpty)
  }

  @Test func `uses the longest qualifying baseline from the same chart samples`() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    let now = try Date("2026-09-06T12:00:00Z", strategy: .iso8601)
    let projection = try #require(ReadDailyHealthTrend(now: now, calendar: calendar))
    let days = try (1 ... 21).map { offset in
      try #require(calendar.date(byAdding: .day, value: -offset, to: now))
    }
    let resting = days.enumerated().map { index, date in
      measurement(.restingHeartRate, value: 51 + Double(index), date: date)
    }
    let variability = days.map { measurement(.heartRateVariability, value: 45, date: $0, duration: 60) }

    let sleep = Dictionary(uniqueKeysWithValues: days.map { day in
      (calendar.startOfDay(for: day), [DateInterval(start: day.addingTimeInterval(-3600), end: day)])
    })
    let expected = try #require(HealthBaselineRange(lowerBound: 53, median: 61, upperBound: 69))
    #expect(projection(.restingHeartRate, from: resting).baseline?.range == expected)
    #expect(projection(.heartRateVariability, from: Array(variability.dropLast()), asleepByWakeDay: sleep).baseline?
      .window == .twoWeeks)
    let variabilityRange = try #require(HealthBaselineRange(lowerBound: 45, median: 45, upperBound: 45))
    #expect(projection(.heartRateVariability, from: variability, asleepByWakeDay: sleep).baseline?
      .range == variabilityRange)
  }
}
