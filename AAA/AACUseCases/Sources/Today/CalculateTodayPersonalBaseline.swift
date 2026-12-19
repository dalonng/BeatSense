import AANModels
import AARFoundation
import Foundation

struct CalculateTodayPersonalBaseline: Sendable {
  struct Reading<Sample: Sendable>: Sendable {
    let latest: Sample?
    let assessment: TodayBaselineAssessment
    let baseline: PersonalHealthBaseline?
  }

  let queryInterval: DateInterval
  private let calendar: Calendar
  private let todayStart: Date
  private let recentStart: Date

  init?(recentInterval: DateInterval, calendar: Calendar) {
    guard let history = PersonalHealthBaseline.Window.fourWeeks.history(before: recentInterval.end, calendar: calendar)
    else {
      return nil
    }
    queryInterval = DateInterval(start: history.start, end: recentInterval.end)
    self.calendar = calendar
    todayStart = history.end
    recentStart = recentInterval.start
  }

  func restingHeartRate(
    _ samples: [SourcedHealthSample<RestingHeartRateSample>]
  ) -> Reading<RestingHeartRateSample> {
    assess(samples, using: .init(value: \.beatsPerMinute, date: \.date, method: .latest, calendar: calendar))
  }

  func heartRateVariability(
    _ samples: [SourcedHealthSample<HeartRateVariabilitySample>]
  ) -> Reading<HeartRateVariabilitySample> {
    assess(samples, using: .init(
      value: \.sdnnMilliseconds, date: \.date, method: .medianInComparablePeriod, calendar: calendar
    ))
  }

  private func assess<Sample: Sendable>(
    _ samples: [SourcedHealthSample<Sample>],
    using aggregation: AggregateComparableHealthReadings<Sample>
  ) -> Reading<Sample> {
    let date = aggregation.date
    let usable = samples.filter {
      let end = $0.sample[keyPath: date]
      return queryInterval.halfOpenRange.contains(end) && aggregation.isUsable($0)
    }
    guard let reference = aggregation.latest(in: usable) else {
      return Reading(latest: nil, assessment: .init(todayValue: nil, status: .building, window: nil), baseline: nil)
    }

    let latest = reference.sample[keyPath: date] >= recentStart ? reference.sample : nil
    let recording = aggregation.reference(for: reference)
    let matched = usable.filter { aggregation.matchesRecording($0, to: recording) }
    // Group once. HRV compares a single local clock period, while resting heart rate uses the whole day.
    let periods = Dictionary(grouping: matched) { reading in
      recording.period == nil ? nil : aggregation.period(for: reading)
    }.mapValues { readings in
      Dictionary(grouping: readings) { calendar.startOfDay(for: $0.sample[keyPath: date]) }
    }
    let selection = selectWindow(for: periods.mapValues { Array($0.keys) }, referencePeriod: recording.period)
    let days = periods[selection.period] ?? [:]
    let todayValue = days[todayStart].flatMap { aggregation.dailyValue(in: $0) }
    let baseline = selection.history.flatMap { history -> PersonalHealthBaseline? in
      let values = days.compactMap { day, readings in
        history.halfOpenRange.contains(day) ? aggregation.dailyValue(in: readings) : nil
      }.sorted()
      guard let lower = healthPercentile(0.1, of: values),
            let median = healthPercentile(0.5, of: values),
            let upper = healthPercentile(0.9, of: values),
            let range = HealthBaselineRange(lowerBound: lower, median: median, upperBound: upper)
      else {
        return nil
      }
      return PersonalHealthBaseline(
        range: range, history: history, timeZone: calendar.timeZone, calculatedAt: queryInterval.end,
        validDays: values.count, sourceIdentifier: recording.sourceIdentifier,
        deviceIdentifier: recording.deviceIdentifier,
        period: selection.period, recordingDuration: recording.duration
      )
    }
    let status = Self.status(for: todayValue, baseline: baseline?.range)
    let assessment = TodayBaselineAssessment(todayValue: todayValue, status: status, window: baseline?.window)
    return Reading(latest: latest, assessment: assessment, baseline: baseline)
  }

  private func selectWindow(
    for daysByPeriod: [Int?: [Date]], referencePeriod: Int?
  ) -> (period: Int?, history: DateInterval?) {
    // In a tie keep the earlier clock period. Resting heart rate has only the all-day (nil) key.
    let ordered = daysByPeriod.sorted { ($0.key ?? 0) < ($1.key ?? 0) }
    // Without a qualifying baseline, keep showing today's median for the best 28-day period.
    var fallback = referencePeriod
    for window in PersonalHealthBaseline.Window.allCases {
      guard let history = window.history(before: todayStart, calendar: calendar) else {
        continue
      }
      var bestPeriod = referencePeriod
      var bestCount = 0
      for (period, days) in ordered {
        let count = days.count(where: history.halfOpenRange.contains)
        if count > bestCount {
          bestPeriod = period
          bestCount = count
        }
      }
      if bestCount >= window.minimumValidDays {
        return (bestPeriod, history)
      }
      if window == .fourWeeks {
        fallback = bestPeriod
      }
    }
    return (fallback, nil)
  }

  private static func status(for todayValue: Double?, baseline: HealthBaselineRange?) -> TodayBaselineAssessment
    .Status
  {
    guard let range = baseline else {
      return .building
    }
    guard let todayValue else {
      return .noCurrentReading
    }
    let position: TodayBaselineAssessment.Position = if todayValue < range.lowerBound {
      .belowRange
    } else if todayValue > range.upperBound {
      .aboveRange
    } else {
      .withinRange
    }
    return .compared(difference: todayValue - range.median, position: position)
  }
}
