@testable import AAGComponents
import AANModels
import Foundation
import Testing

struct RespiratoryRateTimelineTests {
  @Test func `an empty day keeps the full time axis and has no summary`() throws {
    let calendar = Calendar.current
    let day = try #require(calendar.dateInterval(of: .day, for: .now))
    let outside = [
      IntradayHealthPoint(date: day.start.addingTimeInterval(-1), value: 15),
      IntradayHealthPoint(date: day.end, value: 16),
    ]
    let timeline = RespiratoryRateTimeline(day: day, points: outside, calendar: calendar)
    #expect(timeline.points.isEmpty)
    #expect(timeline.interval == day)
  }

  @Test func `a single reading uses its local hour and the displayed precision at both reference limits`() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "Asia/Kathmandu"))
    let day = try #require(calendar.dateInterval(of: .day, for: .now))
    let cases: [(Double, LocalizedStringResource)] = [
      (11.9, .todayRespiratoryRateBelowRange),
      (11.99, .todayRespiratoryRateWithinRange),
      (12, .todayRespiratoryRateWithinRange),
      (20, .todayRespiratoryRateWithinRange),
      (20.01, .todayRespiratoryRateWithinRange),
      (20.1, .todayRespiratoryRateAboveRange),
    ]
    for (value, label) in cases {
      let point = IntradayHealthPoint(date: day.start.addingTimeInterval(6.5 * 3600), value: value)
      let timeline = RespiratoryRateTimeline(day: day, points: [point], calendar: calendar)
      #expect(timeline.interval == DateInterval(start: day.start, duration: 7 * 3600))
      #expect(timeline.points.last?.reading == point)
      #expect(timeline.points.last?.referenceLabel == label)
    }
  }

  @Test func `consecutive repeated hours connect and an unmeasured hour breaks the line`() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
    let first = try Date("2026-11-01T05:30:00Z", strategy: .iso8601)
    let day = try #require(calendar.dateInterval(of: .day, for: first))
    let points = [0.0, 1, 3].map { offset in
      IntradayHealthPoint(date: first.addingTimeInterval(offset * 3600), value: 14)
    }
    let timeline = RespiratoryRateTimeline(day: day, points: points, calendar: calendar)
    #expect(timeline.points.map(\.reading) == points)
    #expect(timeline.points.map(\.segment) == [0, 0, 1])
    #expect(timeline.interval == DateInterval(start: day.start, duration: 5 * 3600))
  }
}
