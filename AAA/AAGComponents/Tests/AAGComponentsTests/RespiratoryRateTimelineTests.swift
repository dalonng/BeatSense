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
    #expect(timeline.nearestReading(to: day.start) == nil)
    #expect(timeline.interval == day)
  }

  @Test func `a single reading uses its local hour`() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "Asia/Kathmandu"))
    let day = try #require(calendar.dateInterval(of: .day, for: .now))
    let point = IntradayHealthPoint(date: day.start.addingTimeInterval(6.5 * 3600), value: 14)
    let timeline = RespiratoryRateTimeline(day: day, points: [point], calendar: calendar)
    #expect(timeline.interval == DateInterval(start: day.start, duration: 7 * 3600))
    #expect(timeline.points.map(\.reading) == [point])
    #expect(timeline.nearestReading(to: point.date.addingTimeInterval(-10)) == point)
  }

  @Test func `the latest reading anchors ten minute spacing across an hour boundary`() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    let latest = try Date("2026-11-01T01:00:00Z", strategy: .iso8601)
    let day = try #require(calendar.dateInterval(of: .day, for: latest))
    func point(_ offset: TimeInterval, _ value: Double) -> IntradayHealthPoint {
      IntradayHealthPoint(date: latest.addingTimeInterval(offset), value: value)
    }
    let first = point(-1200, 12.5)
    let middle = point(-600, 15.3)
    let last = point(0, 13.8)
    let points = [point(-1201, 13), first, point(-1199, 14), middle, point(-599, 15), point(-1, 16), last, last]
    let timeline = RespiratoryRateTimeline(day: day, points: points, calendar: calendar)
    #expect(timeline.points.map(\.reading) == [first, middle, last])
    #expect(timeline.nearestReading(to: latest.addingTimeInterval(-599)) == middle)
    #expect(timeline.nearestReading(to: latest.addingTimeInterval(-299)) == last)
    #expect(timeline.nearestReading(to: day.start) == first)
    #expect(timeline.nearestReading(to: timeline.interval.end) == last)
    #expect(timeline.interval == DateInterval(start: day.start, duration: 2 * 3600))
  }

  @Test func `the point callout compares the measured value independently of the daily average`() throws {
    let reference = try referenceRange(.respiratoryRate, 14 ... 18)
    let day = DateInterval(start: Date(timeIntervalSinceReferenceDate: 0), duration: 86400)
    let points = [10.0, 16, 22].enumerated().map { index, value in
      IntradayHealthPoint(date: day.start.addingTimeInterval(Double(index * 600)), value: value)
    }
    let timeline = RespiratoryRateTimeline(day: day, points: points, calendar: .current)
    let labels = points.map { point in
      timeline.nearestReading(to: point.date).flatMap {
        TodayReferenceComparison(metric: .respiratoryRate, value: $0.value, reference: reference)?.status.label
      }
    }
    #expect(labels == [.todayReferenceBelowRange, .todayReferenceNormal, .todayReferenceAboveRange])
  }

  @Test func `both occurrences of a repeated local hour connect but a missing hour breaks the line`() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
    let first = try Date("2026-11-01T05:30:00Z", strategy: .iso8601)
    let day = try #require(calendar.dateInterval(of: .day, for: first))
    let points = [0.0, 1, 3].map { offset in
      IntradayHealthPoint(date: first.addingTimeInterval(offset * 3600), value: 14)
    }
    let timeline = RespiratoryRateTimeline(day: day, points: points, calendar: calendar)
    #expect(timeline.points.map(\.reading) == points)
    #expect(timeline.points[0].segment == timeline.points[1].segment)
    #expect(timeline.points[1].segment != timeline.points[2].segment)
    #expect(timeline.nearestReading(to: first.addingTimeInterval(3600)) == points[1])
    #expect(timeline.interval == DateInterval(start: day.start, duration: 5 * 3600))
  }
}
