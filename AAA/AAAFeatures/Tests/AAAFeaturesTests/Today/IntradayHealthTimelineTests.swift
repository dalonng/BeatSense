@testable import AACUseCases
import AANModels
import Foundation
import Testing

struct IntradayHealthTimelineTests {
  @Test func `blood oxygen keeps the same latest reading as Today when timestamps tie`() throws {
    let now = try Date("2026-11-20T12:00:00Z", strategy: .iso8601)
    let today = try #require(ReadTodayHealth(now: now, calendar: Calendar(identifier: .gregorian)))
    let hour = DateInterval(start: now.addingTimeInterval(-3600), end: now)
    let latest = now.addingTimeInterval(-60)
    let samples = [
      measurement(.bloodOxygen, value: 0.94, date: latest),
      measurement(.bloodOxygen, value: 0.98, date: latest),
      measurement(.bloodOxygen, value: 0.96, date: hour.start),
    ]
    var timeline = IntradayHealthTimeline(interval: hour)
    for sample in samples {
      timeline.add(sample)
    }
    let detail = timeline.readings
    #expect(detail.points.last?.value == 0.98)
    #expect(detail.latest == IntradayHealthPoint(date: latest, value: 0.94))
    #expect(today(.bloodOxygen, from: samples).reading == .bloodOxygen(.init(saturation: 0.94, date: latest)))
  }

  @Test func `empty blood oxygen windows do not reuse a nearby reading`() {
    let hour = DateInterval(start: Date(timeIntervalSinceReferenceDate: 0), duration: 3600)
    var timeline = IntradayHealthTimeline(interval: hour)
    timeline.add(measurement(.bloodOxygen, value: 0.98, date: hour.start.addingTimeInterval(-1)))
    timeline.add(measurement(.bloodOxygen, value: 0.97, date: hour.end))
    #expect(timeline.readings.latest == nil)
  }

  @Test func `all three respiratory averages use original measurements before chart downsampling`() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "Asia/Kathmandu"))
    let now = try Date("2026-11-20T06:00:00Z", strategy: .iso8601)
    let day = try #require(calendar.dateInterval(of: .day, for: now))
    let today = try #require(ReadTodayHealth(now: now, calendar: calendar))
    let trends = try #require(ReadDailyHealthTrend(now: now, calendar: calendar))
    let metric = TodayHealthMetric.respiratoryRate
    #expect(today.queryInterval(for: metric) == DateInterval(start: day.start, end: now))

    let samples = (0 ..< 200).reversed().map { index in
      measurement(metric, value: index == 199 ? 24 : 12, date: day.start.addingTimeInterval(Double(index)))
    }
    var timeline = IntradayHealthTimeline(interval: day)
    for sample in samples {
      timeline.add(sample)
    }
    let detail = timeline.readings
    #expect(detail.points.map(\.value) == [12, 24])
    let average = try #require(detail.respiratoryRateAverage)
    #expect(abs(average - 12.06) < 0.000001)
    let expected = DailyHealthValue(day: day.start, value: average)
    #expect(today(metric, from: samples).reading == .respiratoryRateAverage(expected))
    #expect(trends(metric, from: samples).readings == [expected])
  }

  @Test func `respiratory averages use local end dates and ignore invalid and out-of-window readings`() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
    let now = try Date("2026-11-01T08:00:00Z", strategy: .iso8601)
    let day = try #require(calendar.dateInterval(of: .day, for: now))
    let today = try #require(ReadTodayHealth(now: now, calendar: calendar))
    let trends = try #require(ReadDailyHealthTrend(now: now, calendar: calendar))
    let metric = TodayHealthMetric.respiratoryRate
    let previous = day.start.addingTimeInterval(-1)
    let invalid = [0.0, -1, Double.nan, .infinity].map { measurement(metric, value: $0, date: day.start) }
    let other = [
      measurement(metric, value: 30, date: now),
      measurement(metric, value: 18, date: previous),
    ] + invalid
    var timeline = IntradayHealthTimeline(interval: today.queryInterval(for: metric))
    for sample in other {
      timeline.add(sample)
    }
    #expect(timeline.readings.points.isEmpty)
    #expect(timeline.readings.respiratoryRateAverage == nil)
    #expect(today(metric, from: other).reading == .empty)

    let valid = try [
      measurement(metric, value: 16, date: Date("2026-11-01T06:30:00Z", strategy: .iso8601)),
      measurement(metric, value: 14, date: Date("2026-11-01T05:30:00Z", strategy: .iso8601)),
      measurement(metric, value: 12, date: day.start, duration: 60),
    ]
    for sample in valid {
      timeline.add(sample)
    }
    let samples = (other + valid).sorted { $0.endDate > $1.endDate }
    let expected = DailyHealthValue(day: day.start, value: 14)
    #expect(today(metric, from: samples).reading == .respiratoryRateAverage(expected))
    #expect(timeline.readings.respiratoryRateAverage == expected.value)
    #expect(timeline.readings.points.map(\.value) == [12, 14, 16])
    #expect(trends(metric, from: samples).readings == [
      DailyHealthValue(day: calendar.startOfDay(for: previous), value: 18), expected,
    ])
  }

  @Test func `keeps sparse readings and both occurrences of a repeated local hour`() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
    let first = try Date("2026-11-01T05:30:00Z", strategy: .iso8601)
    let second = try Date("2026-11-01T06:30:00Z", strategy: .iso8601)
    let day = try #require(calendar.dateInterval(of: .day, for: first))
    #expect(day.duration == 25 * 3600)
    var timeline = IntradayHealthTimeline(interval: day)
    let valid = [
      IntradayHealthPoint(date: day.start, value: 0),
      IntradayHealthPoint(date: first, value: 35),
      IntradayHealthPoint(date: first.addingTimeInterval(1), value: 42),
      IntradayHealthPoint(date: first.addingTimeInterval(2), value: 48),
      IntradayHealthPoint(date: second, value: 46),
    ]
    for point in valid.reversed() {
      timeline.add(measurement(.heartRateVariability, value: point.value, date: point.date))
    }
    timeline.add(measurement(.heartRateVariability, value: 50, date: day.start.addingTimeInterval(-1)))
    timeline.add(measurement(.heartRateVariability, value: 50, date: day.end))
    timeline.add(measurement(.heartRateVariability, value: -1, date: second))
    #expect(timeline.points == valid)
  }

  @Test func `bounds dense days to actual extrema and the latest measurement`() {
    let start = Date(timeIntervalSinceReferenceDate: 100)
    let day = DateInterval(start: start, duration: 86400)
    var timeline = IntradayHealthTimeline(interval: day)
    for index in (0 ..< 96).reversed() {
      let bucket = start.addingTimeInterval(Double(index) * 900)
      timeline.add(measurement(.heartRate, value: 70, date: bucket.addingTimeInterval(2)))
      timeline.add(measurement(.heartRate, value: 90, date: bucket.addingTimeInterval(1)))
      timeline.add(measurement(.heartRate, value: 50, date: bucket))
    }
    let detail = timeline.readings
    let points = detail.points
    #expect(points.count == 193)
    #expect(points.map(\.date) == points.map(\.date).sorted())
    #expect(points.filter { $0.value == 50 }.count == 96)
    #expect(points.filter { $0.value == 90 }.count == 96)
    #expect(points.last == IntradayHealthPoint(date: start.addingTimeInterval(95 * 900 + 2), value: 70))
    #expect(detail.latest == points.last)
  }

  @Test func `reads the hour from original measurements even when the day has been downsampled`() throws {
    let calendar = Calendar.current
    let yesterday = try #require(calendar.date(byAdding: .day, value: -1, to: .now))
    let day = try #require(calendar.dateInterval(of: .day, for: yesterday))
    let hour = try #require(calendar.dateInterval(of: .hour, for: day.start.addingTimeInterval(7200)))
    let samples = (0 ..< 360).map { minute in
      measurement(.heartRate, value: 80, date: day.start.addingTimeInterval(Double(minute * 60)))
    }
    var fullDay = IntradayHealthTimeline(interval: day)
    var singleHour = IntradayHealthTimeline(interval: hour)
    for sample in samples {
      fullDay.add(sample)
      singleHour.add(sample)
    }
    let dayPoints = fullDay.points
    let hourPoints = singleHour.points
    let expected = samples.filter { $0.endDate >= hour.start && $0.endDate < hour.end }.map {
      IntradayHealthPoint(date: $0.endDate, value: $0.value)
    }
    #expect(hourPoints == expected)
    #expect(hourPoints.count == 60)
    #expect(dayPoints.filter { $0.date >= hour.start && $0.date < hour.end }.count < hourPoints.count)
  }
}
