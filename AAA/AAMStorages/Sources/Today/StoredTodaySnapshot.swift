import AANModels
import Foundation

/// A single binary plist restores every card without opening the history database.
struct StoredTodaySnapshot: Codable, Equatable {
  let asOf: Date
  let timeZoneIdentifier: String
  let readings: [String: StoredTodayReading]
  let sleep: Sleep?
  let sleepHeartRate: SleepHeartRate?

  init?(_ snapshot: TodayHealthSnapshot, asOf: Date, timeZone: TimeZone) throws {
    var cards: [String: StoredTodayReading] = [:]
    for (metric, reading) in snapshot.readings {
      cards[metric.rawValue] = StoredTodayReading(reading)
    }
    guard !cards.isEmpty || snapshot.sleep != nil || snapshot.sleepHeartRate != nil else {
      return nil
    }
    self.asOf = asOf
    timeZoneIdentifier = timeZone.identifier
    readings = cards
    sleep = try snapshot.sleep.map(Sleep.init)
    sleepHeartRate = snapshot.sleepHeartRate.map(SleepHeartRate.init)
  }

  func matches(_ other: Self) -> Bool {
    var calendar = Calendar(identifier: .gregorian)
    guard let zone = TimeZone(identifier: timeZoneIdentifier) else {
      return false
    }
    calendar.timeZone = zone
    return isCurrent(now: other.asOf, calendar: calendar) && timeZoneIdentifier == other.timeZoneIdentifier
      && readings == other.readings && sleep == other.sleep && sleepHeartRate == other.sleepHeartRate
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
      guard let reading = readings[metric.rawValue] else {
        continue
      }
      // Infrequent fitness measurements stay visible for the full verified history.
      let interval = metric == .vo2Max ? HealthHistory.interval(through: asOf, calendar: calendar) : recent
      cards[metric] = interval.flatMap { reading.reading(for: metric, in: $0, dayStart: dayStart) }
    }

    var summary: SleepSummary?
    if let sleep, sleep.endDate <= now, calendar.isDate(sleep.endDate, inSameDayAs: now) {
      summary = try sleep.summary()
    }
    let assessment = sleepHeartRate?.assessment
    guard !cards.isEmpty || summary != nil || assessment != nil else {
      return nil
    }
    return TodayHealthSnapshot(readings: cards, sleep: summary, sleepHeartRate: assessment)
  }

  private func isCurrent(now: Date, calendar: Calendar) -> Bool {
    timeZoneIdentifier == calendar.timeZone.identifier && asOf <= now && calendar.isDate(asOf, inSameDayAs: now)
  }

  struct SleepHeartRate: Codable, Equatable {
    let todayValue: Double?
    let comparison: StoredTodayReading.Comparison
    let windowDays: Int?
    let median: Double?

    init(_ assessment: TodayBaselineAssessment) {
      todayValue = assessment.todayValue
      comparison = .init(assessment.status)
      windowDays = assessment.window?.rawValue
      median = assessment.baselineMedian
    }

    var assessment: TodayBaselineAssessment? {
      if let todayValue, !TodayHealthMetric.heartRate.isValidMeasurementValue(todayValue) {
        return nil
      }
      if let median, !TodayHealthMetric.heartRate.isValidMeasurementValue(median) {
        return nil
      }
      guard let result = comparison.assessment(
        for: .heartRate, todayValue: todayValue, windowDays: windowDays, median: median
      ) else {
        return nil
      }
      switch result.status {
      case .building: return result
      case .noCurrentReading: return todayValue == nil && median != nil ? result : nil
      case let .compared(difference, _):
        guard let todayValue, let median, difference == todayValue - median else {
          return nil
        }
        return result
      }
    }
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
