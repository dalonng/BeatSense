import AANModels
import Foundation

/// A single binary plist restores every card without opening the history database.
struct StoredTodaySnapshot: Codable, Equatable {
  let asOf: Date
  let timeZoneIdentifier: String
  let readings: [String: StoredTodayReading]
  let sleep: Sleep?

  init?(_ snapshot: TodayHealthSnapshot, asOf: Date, timeZone: TimeZone) throws {
    var cards: [String: StoredTodayReading] = [:]
    for (metric, reading) in snapshot.readings {
      cards[metric.rawValue] = StoredTodayReading(reading)
    }
    guard !cards.isEmpty || snapshot.sleep != nil else {
      return nil
    }
    self.asOf = asOf
    timeZoneIdentifier = timeZone.identifier
    readings = cards
    sleep = try snapshot.sleep.map(Sleep.init)
  }

  func matches(_ other: Self) -> Bool {
    var calendar = Calendar(identifier: .gregorian)
    guard let zone = TimeZone(identifier: timeZoneIdentifier) else {
      return false
    }
    calendar.timeZone = zone
    return isCurrent(now: other.asOf, calendar: calendar) && timeZoneIdentifier == other.timeZoneIdentifier
      && readings == other.readings && sleep == other.sleep
  }

  func preview(now: Date, calendar: Calendar) throws -> TodayHealthSnapshot? {
    guard isCurrent(now: now, calendar: calendar),
          let start = HealthHistory.recentReadingStart(at: now, calendar: calendar)
    else {
      return nil
    }
    let recent = DateInterval(start: start, end: asOf)
    let dayStart = calendar.startOfDay(for: asOf)
    var cards: [TodayHealthMetric: TodayHealthReading] = [:]
    for metric in TodayHealthMetric.allCases {
      cards[metric] = readings[metric.rawValue]?.reading(for: metric, in: recent, dayStart: dayStart)
    }

    var summary: SleepSummary?
    if let sleep, sleep.endDate <= now, calendar.isDate(sleep.endDate, inSameDayAs: now) {
      summary = try sleep.summary()
    }
    guard !cards.isEmpty || summary != nil else {
      return nil
    }
    return TodayHealthSnapshot(readings: cards, sleep: summary)
  }

  private func isCurrent(now: Date, calendar: Calendar) -> Bool {
    timeZoneIdentifier == calendar.timeZone.identifier && asOf <= now && calendar.isDate(asOf, inSameDayAs: now)
  }

  /// Independent from the versioned SwiftData schema. No session intervals or source identifiers.
  struct Sleep: Codable, Equatable {
    let startDate: Date
    let endDate: Date
    let awake: TimeInterval?
    let asleep: TimeInterval?
    let rem: TimeInterval?
    let core: TimeInterval?
    let deep: TimeInterval?

    init(_ summary: SleepSummary) throws {
      try SleepSummaryValidation.validate(summary)
      startDate = summary.startDate
      endDate = summary.endDate
      awake = summary.stageDurations[.awake]
      asleep = summary.stageDurations[.asleep]
      rem = summary.stageDurations[.rem]
      core = summary.stageDurations[.core]
      deep = summary.stageDurations[.deep]
    }

    func summary() throws -> SleepSummary {
      var durations: [SleepSample.State: TimeInterval] = [:]
      durations[.awake] = awake
      durations[.asleep] = asleep
      durations[.rem] = rem
      durations[.core] = core
      durations[.deep] = deep
      let value = SleepSummary(startDate: startDate, endDate: endDate, stageDurations: durations)
      try SleepSummaryValidation.validate(value)
      return value
    }
  }
}
