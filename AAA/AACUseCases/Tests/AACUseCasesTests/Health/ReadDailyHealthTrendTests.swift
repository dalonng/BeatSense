@testable import AACUseCases
import AANModels
import Foundation
import Testing

struct ReadDailyHealthTrendTests {
  @Test func `sleep duration matches Today across midnight, an awakening and the spring clock change`() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "America/Los_Angeles"))
    let start = try #require(calendar.date(from: .init(year: 2026, month: 3, day: 7, hour: 23)))
    let wake = try #require(calendar.date(from: .init(year: 2026, month: 3, day: 8, hour: 7)))
    let awake = DateInterval(start: start.addingTimeInterval(7200), duration: 1800)
    let session = try #require(SleepSession(stages: [
      .init(interval: DateInterval(start: start, end: awake.start), state: .core),
      .init(interval: awake, state: .awake),
      .init(interval: DateInterval(start: awake.end, end: wake), state: .asleep),
    ]))
    let trend = try #require(ReadDailyHealthTrend(now: wake, calendar: calendar))
    let day = calendar.startOfDay(for: wake)
    let readings = trend.sleepDurations(from: [day: session.asleepIntervals])
    #expect(readings == [.init(day: day, value: 6.5 * 3600)])
    #expect(readings.first?.value == session.summary.asleepDuration)
  }

  @Test func `sleep duration keeps complete nights in wake date order and leaves missing dates empty`() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    let now = try Date("2026-03-20T12:00:00Z", strategy: .iso8601)
    let trend = try #require(ReadDailyHealthTrend(now: now, calendar: calendar))
    let first = trend.interval.start
    let today = calendar.startOfDay(for: now)
    let readings = trend.sleepDurations(from: [
      today: [DateInterval(start: today, duration: 7200)],
      first.addingTimeInterval(86400): [],
      first: [DateInterval(start: first.addingTimeInterval(-3600), duration: 9000)],
      first.addingTimeInterval(-86400): [DateInterval(start: first.addingTimeInterval(-86400), duration: 3600)],
      trend.interval.end: [DateInterval(start: trend.interval.end, duration: 3600)],
    ])
    #expect(readings == [.init(day: first, value: 9000), .init(day: today, value: 7200)])
    #expect(trend.sleepDurations(from: [:]).isEmpty)
  }
}
