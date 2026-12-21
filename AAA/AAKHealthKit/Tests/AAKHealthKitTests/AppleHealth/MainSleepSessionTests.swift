@testable import AAKHealthKit
import AANModels
import Foundation
import Testing

struct MainSleepSessionTests {
  private let midnight = Date(timeIntervalSince1970: 1_767_225_600)

  @Test func `counts duplicate sleep once and subtracts explicit wake from overlapping sleep sources`() throws {
    let samples = [
      sample(64, 489), sample(64, 180), sample(100, 180), sample(180, 400), sample(400, 489),
      sample(150, 160, .awake), sample(159, 161, .awake), sample(760, 800),
    ]
    for order in [samples, Array(samples.reversed())] {
      let result = try #require(summary(order))
      #expect(result == SleepSummary(
        startDate: date(64),
        endDate: date(489),
        stageDurations: [.asleep: 414 * 60, .awake: 11 * 60]
      ))
    }
  }

  @Test func `selects longest sleep ending today across midnight and keeps short gaps out of its duration`() {
    let result = summary([
      sample(-1400, -800), sample(-30, 100), sample(190, 400), sample(750, 810),
    ])
    #expect(result == SleepSummary(startDate: date(-30), endDate: date(400), stageDurations: [.asleep: 340 * 60]))
  }

  @Test func `separates sessions after a longer gap and uses the latest end for equal durations`() {
    let result = summary([sample(30, 90), sample(181, 241)])
    #expect(result == SleepSummary(startDate: date(181), endDate: date(241), stageDurations: [.asleep: 60 * 60]))
  }

  @Test func `attributes each instant once when specific stages overlap or conflict`() throws {
    let samples = [
      sample(0, 100), sample(10, 40, .core), sample(10, 40, .core),
      sample(35, 80, .deep), sample(70, 100, .rem), sample(50, 55, .awake),
    ]
    let expected: [SleepSample.State: TimeInterval] = [
      .core: 25 * 60, .deep: 25 * 60, .rem: 20 * 60, .asleep: 25 * 60, .awake: 5 * 60,
    ]
    for order in [samples, Array(samples.reversed())] {
      let result = try #require(summary(order))
      #expect(result.stageDurations == expected)
      #expect(result.asleepDuration == 95 * 60)
    }
  }

  @Test func `a resolved session cannot contain overlaps or begin or end awake`() {
    #expect(SleepSession(stages: []) == nil)
    #expect(SleepSession(stages: [sample(0, 20), sample(10, 30, .deep)]) == nil)
    #expect(SleepSession(stages: [sample(0, 10, .awake), sample(10, 30)]) == nil)
    #expect(SleepSession(stages: [sample(0, 10), sample(10, 30, .awake)]) == nil)
  }

  @Test func `the chart shows only the selected night and never bridges a gap`() throws {
    let samples = [
      sample(-90, -70, .awake), sample(-60, 100), sample(-60, 10, .core), sample(-50, 0, .core),
      sample(0, 30, .rem), sample(15, 20, .awake), sample(80, 100, .deep), sample(110, 140, .deep),
      sample(140, 155, .awake), sample(300, 330, .core),
    ]
    let expected = [
      sample(-60, 0, .core), sample(0, 10), sample(10, 15, .rem), sample(15, 20, .awake),
      sample(20, 30, .rem), sample(30, 80), sample(80, 100, .deep), sample(110, 140, .deep),
    ]
    for order in [samples, Array(samples.reversed())] {
      let night = try #require(session(order))
      #expect(night.stages == expected)
      #expect(night.summary.asleepDuration == 185 * 60)
      #expect(night.summary.stageDurations[.awake] == 300.0)
    }
  }

  @Test func `unspecified sleep remains unclassified and includes only measured intervals`() throws {
    let night = try #require(session([sample(-100, 10), sample(5, 20), sample(30, 50)]))
    #expect(night.stages == [sample(-100, 20), sample(30, 50)])
    #expect(night.summary.stageDurations == [.asleep: 140 * 60])
  }

  @Test func `reports only observed awakenings inside the selected session`() throws {
    let result = try #require(summary([
      sample(25, 35, .awake), sample(30, 60, .deep), sample(55, 80, .awake),
      sample(90, 120, .rem), sample(115, 290, .awake), sample(300, 320, .core),
    ]))
    #expect(result.startDate == date(35))
    #expect(result.endDate == date(115))
    let expected: [SleepSample.State: TimeInterval] = [.deep: 20 * 60, .rem: 25 * 60, .awake: 25 * 60]
    #expect(result.stageDurations == expected)
    #expect(result.asleepDuration == 45 * 60)
  }

  @Test func `ignores prior waking days future records and intervals without measured sleep`() {
    #expect(summary([sample(-300, -100), sample(10, 10), sample(800, 1200), sample(300, 420, .awake)]) == nil)
    #expect(summary([sample(10, 100), sample(0, 150, .awake)]) == nil)
    #expect(summary([sample(-180, 0)])?.endDate == midnight)
  }

  @Test func `a recent full sync and a correction share the same local wake day chart`() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "Asia/Tokyo"))
    let today = calendar.startOfDay(for: midnight)
    let yesterday = try #require(calendar.date(byAdding: .day, value: -1, to: today))
    let interval = DateInterval(start: date(-2400), end: midnight)
    let stages = [sample(-660, -480, .deep), sample(-480, -180, .core)]
    let night = try #require(SleepSession(stages: stages))
    let visible = [sample(-2100, -1620), sample(-60, 60, .rem)] + stages

    let full = MainSleepSession.batch(
      from: visible, in: interval, wakeDays: yesterday ... midnight, calendar: calendar, retainingStagesFor: midnight
    )
    #expect(full.summaries.count == 2)
    #expect(full.summaries.last == night.summary)
    #expect(full.todaySession == night)
    #expect(full.asleepByWakeDay[today] == [DateInterval(start: date(-660), end: date(-180))])
    #expect(full.asleepByWakeDay[yesterday] == [DateInterval(start: date(-2100), end: date(-1620))])

    let corrected = MainSleepSession.batch(
      from: visible, in: interval, wakeDays: today ... today, calendar: calendar, retainingStagesFor: midnight
    )
    #expect(corrected.summaries == [night.summary])
    #expect(corrected.todaySession == night)
  }

  @Test func `historical batches never keep stages and a deleted night cannot inherit yesterday's chart`() {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    let yesterday = date(-1440)
    let now = date(600)
    let interval = DateInterval(start: date(-2880), end: now)
    let visible = [sample(-1500, -1100, .deep)]
    let older = MainSleepSession.batch(
      from: visible, in: interval, wakeDays: yesterday ... yesterday, calendar: calendar, retainingStagesFor: nil
    )
    #expect(older.summaries.count == 1)
    #expect(older.todaySession == nil)
    #expect(older.asleepByWakeDay.isEmpty)
    let deletion = MainSleepSession.batch(
      from: visible, in: interval, wakeDays: midnight ... midnight, calendar: calendar, retainingStagesFor: now
    )
    #expect(deletion.summaries.isEmpty)
    #expect(deletion.todaySession == nil)
  }

  @Test func `returns only visible main sleeps in a thirty day window in wake day order`() {
    let day = 24 * 60
    let now = date(29 * day + 12 * 60)
    let interval = DateInterval(start: date(-day), end: now)
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    let samples = [
      sample(-1300, -800), sample(-300, 0, .deep), sample(600, 650),
      sample(day + 30, day + 90), sample(day + 600, day + 660, .rem),
      sample(2 * day + 300, 2 * day + 400, .awake),
      sample(29 * day - 90, 29 * day + 60, .core),
      sample(29 * day + 680, 29 * day + 730), sample(30 * day, 30 * day + 120),
    ]
    let results = MainSleepSession.sessions(
      from: samples.reversed(), in: interval, wakingSince: midnight, calendar: calendar
    )
    #expect(results.map(\.summary) == [
      SleepSummary(startDate: date(-300), endDate: midnight, stageDurations: [.deep: 300 * 60]),
      SleepSummary(startDate: date(day + 600), endDate: date(day + 660), stageDurations: [.rem: 60 * 60]),
      SleepSummary(startDate: date(29 * day - 90), endDate: date(29 * day + 60), stageDurations: [.core: 150 * 60]),
    ])
  }

  @Test func `groups by local wake date across a repeated hour and measures elapsed sleep`() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "America/Los_Angeles"))
    let firstDay = try Date("2026-10-31T07:00:00Z", strategy: .iso8601)
    let napEnd = try Date("2026-11-01T01:00:00Z", strategy: .iso8601) // October 31 locally
    let nap = DateInterval(start: napEnd.addingTimeInterval(-3600), end: napEnd)
    let night = try DateInterval(
      start: Date("2026-11-01T06:30:00Z", strategy: .iso8601), // 23:30 PDT
      end: Date("2026-11-01T15:30:00Z", strategy: .iso8601) // 07:30 PST
    )
    let results = MainSleepSession.sessions(
      from: [SleepSample(interval: nap, state: .core), SleepSample(interval: night, state: .deep)],
      in: DateInterval(start: firstDay.addingTimeInterval(-24 * 3600), end: night.end),
      wakingSince: firstDay, calendar: calendar
    )
    #expect(results.map(\.summary) == [
      SleepSummary(startDate: nap.start, endDate: nap.end, stageDurations: [.core: 3600]),
      SleepSummary(startDate: night.start, endDate: night.end, stageDurations: [.deep: 9 * 3600]),
    ])
  }
}

private extension MainSleepSessionTests {
  func date(_ minute: Int) -> Date {
    midnight.addingTimeInterval(TimeInterval(minute) * 60)
  }

  func sample(_ start: Int, _ end: Int, _ state: SleepSample.State = .asleep) -> SleepSample {
    SleepSample(interval: DateInterval(start: date(start), end: date(end)), state: state)
  }

  func summary(_ samples: [SleepSample]) -> SleepSummary? {
    session(samples)?.summary
  }

  func session(_ samples: [SleepSample]) -> SleepSession? {
    let interval = DateInterval(start: date(-1440), end: date(1080))
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    return MainSleepSession.sessions(from: samples, in: interval, wakingSince: midnight, calendar: calendar).first
  }
}
