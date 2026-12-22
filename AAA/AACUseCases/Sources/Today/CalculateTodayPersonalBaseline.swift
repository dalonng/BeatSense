import AANModels
import AARFoundation
import Foundation

struct CalculateTodayPersonalBaseline: Sendable {
  struct Reading<Sample: Sendable>: Sendable {
    let latest: Sample?
    let assessment: TodayBaselineAssessment
    let baseline: PersonalHealthBaseline?
    let dailyValues: [Date: Double]
  }

  let queryInterval: DateInterval
  let vo2MaxInterval: DateInterval
  private let calendar: Calendar
  private let todayStart: Date
  private let recentStart: Date

  init?(recentInterval: DateInterval, calendar: Calendar) {
    guard let history = PersonalHealthBaseline.Window.fourWeeks.history(before: recentInterval.end, calendar: calendar),
          let vo2MaxInterval = HealthHistory.interval(through: recentInterval.end, calendar: calendar)
    else {
      return nil
    }
    queryInterval = DateInterval(start: history.start, end: recentInterval.end)
    self.vo2MaxInterval = vo2MaxInterval
    self.calendar = calendar
    todayStart = history.end
    recentStart = recentInterval.start
  }

  func restingHeartRate(
    _ samples: [SourcedHealthSample<RestingHeartRateSample>]
  ) -> Reading<RestingHeartRateSample> {
    let aggregation = AggregateComparableHealthReadings<RestingHeartRateSample>(
      value: \.beatsPerMinute, date: \.date, metric: .restingHeartRate
    )
    return dailyReadings(samples, in: queryInterval, using: aggregation)
  }

  func vo2Max(_ samples: [SourcedHealthSample<VO2MaxSample>]) -> Reading<VO2MaxSample> {
    let aggregation = AggregateComparableHealthReadings<VO2MaxSample>(
      value: \.millilitersPerKilogramPerMinute, date: \.date, metric: .vo2Max
    )
    return dailyReadings(samples, in: vo2MaxInterval, using: aggregation)
  }

  private func dailyReadings<Sample: Sendable>(
    _ samples: [SourcedHealthSample<Sample>], in interval: DateInterval,
    using aggregation: AggregateComparableHealthReadings<Sample>
  ) -> Reading<Sample> {
    let usable = samples.filter {
      interval.halfOpenRange.contains($0.sample[keyPath: aggregation.date]) && aggregation.isUsable($0)
    }
    let days = Dictionary(grouping: usable) { calendar.startOfDay(for: $0.sample[keyPath: aggregation.date]) }
    return assess(days, using: aggregation)
  }

  func sleepHeartRate(
    _ samples: [SourcedHealthSample<HeartRateSample>], asleepByWakeDay: [Date: [DateInterval]]
  ) -> Reading<HeartRateSample> {
    let aggregation = AggregateComparableHealthReadings<HeartRateSample>(
      value: \.beatsPerMinute, date: \.date, metric: .sleepHeartRate
    )
    let nights = sleepReadings(samples, asleepByWakeDay: asleepByWakeDay, using: aggregation)
    return assess(nights, using: aggregation)
  }

  func heartRateVariability(
    _ samples: [SourcedHealthSample<HeartRateVariabilitySample>], asleepByWakeDay: [Date: [DateInterval]]
  ) -> Reading<HeartRateVariabilitySample> {
    let aggregation = AggregateComparableHealthReadings<HeartRateVariabilitySample>(
      value: \.sdnnMilliseconds, date: \.date, metric: .heartRateVariability
    )
    // HRV also displays the latest raw SDNN reading, which can be outside sleep.
    let latest = samples.lazy.filter { $0.sample.date < queryInterval.end && aggregation.isUsable($0) }
      .max { $0.sample.date < $1.sample.date }
    let nights = sleepReadings(samples, asleepByWakeDay: asleepByWakeDay, using: aggregation)
    return assess(nights, latest: latest, using: aggregation)
  }

  private func sleepReadings<Sample: Sendable>(
    _ samples: [SourcedHealthSample<Sample>], asleepByWakeDay: [Date: [DateInterval]],
    using aggregation: AggregateComparableHealthReadings<Sample>
  ) -> [Date: [SourcedHealthSample<Sample>]] {
    guard !asleepByWakeDay.isEmpty else {
      return [:]
    }
    // The store already supplies descending samples. Avoid copying and sorting the full heart rate window.
    let date = aggregation.date
    var ordered = samples
    if samples.indices.dropFirst()
      .contains(where: { samples[$0 - 1].sample[keyPath: date] < samples[$0].sample[keyPath: date] })
    {
      ordered.sort { $0.sample[keyPath: date] > $1.sample[keyPath: date] }
    }
    // Walk disjoint sleep intervals and measurements once, including the evening before the first wake day.
    var index = 0
    var nights: [Date: [SourcedHealthSample<Sample>]] = [:]
    for day in asleepByWakeDay.keys.sorted(by: >) where day <= todayStart {
      for interval in asleepByWakeDay[day, default: []].reversed() where interval.end <= queryInterval.end {
        while index < ordered.count {
          let reading = ordered[index]
          let end = reading.sample[keyPath: date]
          guard end >= interval.start else {
            break
          }
          index += 1
          // A positive recording can end at wake-up. A zero-duration point uses [start, end).
          guard end < queryInterval.end, end <= interval.end, aggregation.isUsable(reading),
                reading.duration <= end.timeIntervalSince(interval.start),
                reading.duration > 0 || end < interval.end
          else {
            continue
          }
          nights[day, default: []].append(reading)
        }
      }
    }
    return nights
  }

  private func assess<Sample: Sendable>(
    _ days: [Date: [SourcedHealthSample<Sample>]], latest: SourcedHealthSample<Sample>? = nil,
    using aggregation: AggregateComparableHealthReadings<Sample>
  ) -> Reading<Sample> {
    // Only a reading eligible for this comparison may change its reference device or duration.
    let reference = days.keys.max().flatMap { aggregation.latest(in: days[$0, default: []]) }
    let isVO2Max = aggregation.metric == .vo2Max
    let start = isVO2Max ? vo2MaxInterval.start : recentStart
    let recent = (latest ?? reference).flatMap { $0.sample[keyPath: aggregation.date] >= start ? $0.sample : nil }
    guard let reference else {
      return Reading(
        latest: recent,
        assessment: .init(todayValue: nil, status: .building, window: nil),
        baseline: nil,
        dailyValues: [:]
      )
    }
    let recording = aggregation.reference(for: reference)
    let dailyValues = days.compactMapValues { readings in
      aggregation.dailyValue(in: readings.filter { aggregation.matchesRecording($0, to: recording) })
    }
    // A sparse last reading can be weeks old. Never include that day in its own reference range.
    let comparisonDay = isVO2Max ? calendar.startOfDay(for: reference.sample[keyPath: aggregation.date]) : todayStart
    let todayValue = dailyValues[comparisonDay]
    let baseline = baseline(
      for: dailyValues, recording: recording, before: comparisonDay,
      windows: isVO2Max ? [.ninetyDays] : PersonalHealthBaseline.Window.adaptive
    )
    let status = Self.status(for: todayValue, baseline: baseline?.range)
    let assessment = TodayBaselineAssessment(
      todayValue: todayValue, status: status, window: baseline?.window, baselineMedian: baseline?.range.median
    )
    return Reading(latest: recent, assessment: assessment, baseline: baseline, dailyValues: dailyValues)
  }

  private func baseline(
    for dailyValues: [Date: Double],
    recording: ComparableHealthReference, before comparisonDay: Date, windows: [PersonalHealthBaseline.Window]
  ) -> PersonalHealthBaseline? {
    for window in windows {
      guard let history = window.history(before: queryInterval.end, calendar: calendar) else {
        continue
      }
      let values = dailyValues.compactMap { day, value in
        day < comparisonDay && history.halfOpenRange.contains(day) ? value : nil
      }.sorted()
      guard values.count >= window.minimumValidDays,
            let lower = healthPercentile(0.1, of: values),
            let median = healthPercentile(0.5, of: values),
            let upper = healthPercentile(0.9, of: values),
            let range = HealthBaselineRange(lowerBound: lower, median: median, upperBound: upper)
      else {
        continue
      }
      return PersonalHealthBaseline(
        range: range, history: history, timeZone: calendar.timeZone, calculatedAt: queryInterval.end,
        validDays: values.count, sourceIdentifier: recording.sourceIdentifier,
        deviceIdentifier: recording.deviceIdentifier, recordingDuration: recording.duration
      )
    }
    return nil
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
