@testable import AACUseCases
import AANModels
import Foundation
import Testing

struct LongevityWindowTests {
  @Test func `six local months split at midnight with the latest valid reading per date`() throws {
    let window = try windowEndingJune30()
    let first = try Date("2026-01-01T05:00:00Z", strategy: .iso8601)
    let split = try Date("2026-04-01T04:00:00Z", strategy: .iso8601)
    let now = window.interval.end
    #expect(window.interval.start == first)
    #expect(window.recentStart == split)

    let daily = window.daily(.restingHeartRate, from: [
      reading(now, 99), reading(now - 1, 80, .vo2Max), reading(now - 2, .nan),
      reading(now - 3, 66), reading(now - 4, 60), reading(split, 62),
      reading(split - 1, 58), reading(first, 52), reading(first - 1, 65),
    ])
    #expect(window.trend(daily) == .comparison(
      recent: .init(value: 64, days: 2), previous: .init(value: 55, days: 2)
    ))
    #expect(window.trend([:]) == .comparison(recent: nil, previous: nil))
  }

  @Test func `sleep compares adjacent wake dates by local midpoint around midnight and DST`() throws {
    let window = try windowEndingJune30()
    // In New York the first two midpoints are 23:50 EST and 00:10 EDT. March 10 has no sleep.
    let nights = try ["2026-03-08T04:50:00Z", "2026-03-09T04:10:00Z", "2026-03-11T07:00:00Z"].map { stamp in
      let midpoint = try Date(stamp, strategy: .iso8601)
      return SleepSummary(
        startDate: midpoint - 4 * 3600, endDate: midpoint + 4 * 3600,
        stageDurations: [.core: 7 * 3600, .awake: 3600]
      )
    }
    let sleep = window.sleep(window.sleepDays(from: nights))
    #expect(sleep.duration == .comparison(recent: nil, previous: .init(value: 7 * 3600, days: 3)))
    #expect(sleep.regularity == .comparison(recent: nil, previous: .init(value: 20 * 60, days: 1)))
  }

  @Test func `fitness age requires three distinct dates and uses the median of their daily values`() throws {
    let window = try windowEndingJune30()
    let first = window.interval.start
    let recent = window.recentStart
    var samples = [reading(recent, 39.7, .vo2Max), reading(first + 60, 18, .vo2Max), reading(first, 49, .vo2Max)]
    let twoDays = window.daily(.vo2Max, from: samples)
    #expect(LongevityWindow.fitnessAge(daily: twoDays, months: 468, sex: .male) == .insufficient)
    samples.insert(reading(window.interval.end - 1, 42, .vo2Max), at: 0)
    let threeDays = window.daily(.vo2Max, from: samples)
    #expect(LongevityWindow.fitnessAge(daily: threeDays, months: 479, sex: .male) == .estimate(.years(35), actual: 39))
    #expect(LongevityWindow.fitnessAge(daily: threeDays, months: nil, sex: .male) == .profileMissing)
    #expect(LongevityWindow.fitnessAge(daily: threeDays, months: 479, sex: nil) == .profileMissing)
    for months in [20 * 12 - 1, 90 * 12] {
      #expect(LongevityWindow.fitnessAge(daily: threeDays, months: months, sex: .male) == .outsideRange)
    }
  }

  @Test func `correcting one cached midpoint changes both adjacent shifts across the period split`() throws {
    let window = try windowEndingJune30()
    let first = window.recentStart - 86400
    let second = window.recentStart
    let third = window.recentStart + 86400
    let night = LongevitySleepDay(duration: 7 * 3600, midpoint: 23 * 3600)
    var daily = [first: night, second: night, third: night]
    #expect(window.sleep(daily).regularity == .comparison(recent: .init(value: 0, days: 2), previous: nil))
    daily[second] = .init(duration: 8 * 3600, midpoint: 3600)
    let corrected = window.sleep(daily)
    #expect(corrected.regularity == .comparison(recent: .init(value: 7200, days: 2), previous: nil))
    #expect(corrected.duration == .comparison(
      recent: .init(value: 7.5 * 3600, days: 2), previous: .init(value: 7 * 3600, days: 1)
    ))
    daily[second] = nil
    #expect(window.sleep(daily).regularity == .comparison(recent: nil, previous: nil))
  }

  private func windowEndingJune30() throws -> LongevityWindow {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
    let now = try Date("2026-07-01T02:00:00Z", strategy: .iso8601)
    return try #require(LongevityWindow(now: now, calendar: calendar))
  }

  private func reading(
    _ date: Date,
    _ value: Double,
    _ metric: TodayHealthMetric = .restingHeartRate
  ) -> HealthMeasurement {
    HealthMeasurement(
      metric: metric, healthKitUUID: UUID(), ordinal: 0, startDate: date, endDate: date,
      value: value, sourceIdentifier: "watch", deviceIdentifier: nil
    )
  }
}
