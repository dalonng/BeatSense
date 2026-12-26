@testable import AACUseCases
import AANModels
import Foundation
import Testing

struct LongevityWindowTests {
  @Test func `six local months split at midnight with the latest valid reading per date`() throws {
    let window = try newYorkWindow()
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
    #expect(window.trend(daily, coverage: .daily) == .summary(
      recent: .init(value: 64, days: 2), previous: .init(value: 55, days: 2)
    ))
    #expect(window.trend([:], coverage: .daily) == .summary(recent: nil, previous: nil))
  }

  @Test func `daily metrics choose the longest period meeting both minimums and count recorded zeros`() throws {
    let window = try newYorkWindow()
    let days = try lastDays(136, in: window)
    // June 30 is day 0. March 31, the last day of the previous quarter, is day 91.
    var daily = Dictionary(uniqueKeysWithValues: days.prefix(45).map { ($0, 0.0) })
    for day in days[91 ... 135] {
      daily[day] = 20
    }
    #expect(window.trend(daily, coverage: .daily) == .comparison(
      period: .threeMonths, recent: .init(value: 0, days: 45), previous: .init(value: 20, days: 45)
    ))
    daily[days[91]] = nil
    #expect(window.trend(daily, coverage: .daily) == .comparison(
      period: .thirtyDays, recent: .init(value: 0, days: 30), previous: .init(value: 0, days: 15)
    ))
    daily[days[44]] = nil
    #expect(window.trend(daily, coverage: .daily) == .comparison(
      period: .sevenDays, recent: .init(value: 0, days: 7), previous: .init(value: 0, days: 7)
    ))
  }

  @Test func `weeks include today and split at local midnight across the autumn clock change`() throws {
    let window = try newYorkWindow(ending: "2026-11-08T03:00:00Z")
    let days = try lastDays(15, in: window)
    var daily = [days[14]: 8.0]
    for offset in [0, 1, 2, 6] {
      daily[days[offset]] = 0
      daily[days[offset + 7]] = 4
    }
    #expect(window.trend(daily, coverage: .daily) == .comparison(
      period: .sevenDays, recent: .init(value: 0, days: 4), previous: .init(value: 4, days: 4)
    ))
    daily[days[0]] = nil
    #expect(window.trend(daily, coverage: .daily) == .summary(recent: .init(value: 3, days: 8), previous: nil))
  }

  @Test func `sparse cardio fitness uses its own thresholds and excludes readings outside the selected periods`(
  ) throws {
    let window = try newYorkWindow()
    let days = try lastDays(121, in: window)
    var daily: [Date: Double] = [
      days[0]: 42, days[29]: 42, days[30]: 38, days[59]: 38, days[60]: 60,
      days[91]: 36, days[100]: 36, days[120]: 36,
    ]
    #expect(window.trend(daily, coverage: .cardioFitness) == .comparison(
      period: .threeMonths, recent: .init(value: 44, days: 5), previous: .init(value: 36, days: 3)
    ))
    daily[days[120]] = nil
    #expect(window.trend(daily, coverage: .cardioFitness) == .comparison(
      period: .thirtyDays, recent: .init(value: 42, days: 2), previous: .init(value: 38, days: 2)
    ))
    daily = [days[0]: 41, days[6]: 41, days[7]: 38, days[13]: 38]
    #expect(window.trend(daily, coverage: .cardioFitness) == .comparison(
      period: .sevenDays, recent: .init(value: 41, days: 2), previous: .init(value: 38, days: 2)
    ))
    daily[days[7]] = nil
    #expect(window.trend(daily, coverage: .cardioFitness) == .summary(
      recent: .init(value: 40, days: 3), previous: nil
    ))
  }

  @Test func `sleep duration and adjacent midpoint shifts choose periods independently`() throws {
    let window = try newYorkWindow()
    let days = try lastDays(60, in: window)
    // Four consecutive nights per week give three shifts. The isolated nights only count for duration.
    let offsets = [0, 1, 2, 3, 7, 8, 9, 10] + Array(stride(from: 14, through: 26, by: 2))
      + Array(stride(from: 30, through: 58, by: 2))
    let night = LongevitySleepDay(duration: 7 * 3600, midpoint: 3600)
    let sleep = window.sleep(Dictionary(uniqueKeysWithValues: offsets.map { (days[$0], night) }))
    let duration = ReadLongevity.Average(value: night.duration, days: 15)
    #expect(sleep.duration == .comparison(period: .thirtyDays, recent: duration, previous: duration))
    #expect(sleep.regularity == .comparison(
      period: .sevenDays, recent: .init(value: 0, days: 3), previous: .init(value: 0, days: 3)
    ))
  }

  @Test func `sleep regularity drops to a shorter period when one side loses a qualifying shift`() throws {
    let window = try newYorkWindow()
    let days = try lastDays(122, in: window)
    // Three runs of nights produce 19 + 11 shifts in the recent quarter and 30 in the prior one.
    let offsets = Array(0 ... 19) + Array(30 ... 41) + Array(91 ... 121)
    let night = LongevitySleepDay(duration: 7 * 3600, midpoint: 3600)
    var nights = Dictionary(uniqueKeysWithValues: offsets.map { (days[$0], night) })
    #expect(window.sleep(nights).regularity == .comparison(
      period: .threeMonths, recent: .init(value: 0, days: 30), previous: .init(value: 0, days: 30)
    ))
    nights[days[41]] = nil
    #expect(window.sleep(nights).regularity == .comparison(
      period: .thirtyDays, recent: .init(value: 0, days: 19), previous: .init(value: 0, days: 10)
    ))
    nights[days[40]] = nil
    #expect(window.sleep(nights).regularity == .comparison(
      period: .sevenDays, recent: .init(value: 0, days: 7), previous: .init(value: 0, days: 7)
    ))
  }

  @Test func `sleep compares adjacent wake dates by local midpoint around midnight and DST`() throws {
    let window = try newYorkWindow()
    // In New York the first two midpoints are 23:50 EST and 00:10 EDT. March 10 has no sleep.
    let nights = try ["2026-03-08T04:50:00Z", "2026-03-09T04:10:00Z", "2026-03-11T07:00:00Z"].map { stamp in
      let midpoint = try Date(stamp, strategy: .iso8601)
      return SleepSummary(
        startDate: midpoint - 4 * 3600, endDate: midpoint + 4 * 3600,
        stageDurations: [.core: 7 * 3600, .awake: 3600]
      )
    }
    let sleep = window.sleep(window.sleepDays(from: nights))
    #expect(sleep.duration == .summary(recent: nil, previous: .init(value: 7 * 3600, days: 3)))
    #expect(sleep.regularity == .summary(recent: nil, previous: .init(value: 20 * 60, days: 1)))
  }

  @Test func `fitness age requires three distinct dates and uses the median of their daily values`() throws {
    let window = try newYorkWindow()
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
    let window = try newYorkWindow()
    let first = window.recentStart - 86400
    let second = window.recentStart
    let third = window.recentStart + 86400
    let night = LongevitySleepDay(duration: 7 * 3600, midpoint: 23 * 3600)
    var daily = [first: night, second: night, third: night]
    #expect(window.sleep(daily).regularity == .summary(recent: .init(value: 0, days: 2), previous: nil))
    daily[second] = .init(duration: 8 * 3600, midpoint: 3600)
    let corrected = window.sleep(daily)
    #expect(corrected.regularity == .summary(recent: .init(value: 7200, days: 2), previous: nil))
    #expect(corrected.duration == .summary(
      recent: .init(value: 7.5 * 3600, days: 2), previous: .init(value: 7 * 3600, days: 1)
    ))
    daily[second] = nil
    #expect(window.sleep(daily).regularity == .summary(recent: nil, previous: nil))
  }

  private func newYorkWindow(ending timestamp: String = "2026-07-01T02:00:00Z") throws -> LongevityWindow {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
    let now = try Date(timestamp, strategy: .iso8601)
    return try #require(LongevityWindow(now: now, calendar: calendar))
  }

  private func lastDays(_ count: Int, in window: LongevityWindow) throws -> [Date] {
    let today = window.calendar.startOfDay(for: window.interval.end)
    return try (0 ..< count).map { offset in
      try #require(window.calendar.date(byAdding: .day, value: -offset, to: today))
    }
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
