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
    let aggregation = AggregateComparableHealthReadings<RestingHeartRateSample>(
      value: \.beatsPerMinute, date: \.date, method: .latest
    )
    let usable = samples.filter { queryInterval.halfOpenRange.contains($0.sample.date) && aggregation.isUsable($0) }
    let days = Dictionary(grouping: usable) { calendar.startOfDay(for: $0.sample.date) }
    return assess(days, latest: aggregation.latest(in: usable), using: aggregation)
  }

  func heartRateVariability(
    _ samples: [SourcedHealthSample<HeartRateVariabilitySample>], asleepByWakeDay: [Date: [DateInterval]]
  ) -> Reading<HeartRateVariabilitySample> {
    let aggregation = AggregateComparableHealthReadings<HeartRateVariabilitySample>(
      value: \.sdnnMilliseconds, date: \.date, method: .median
    )
    let usable = samples.filter { $0.sample.date < queryInterval.end && aggregation.isUsable($0) }
    let nights = sleepReadings(usable, asleepByWakeDay: asleepByWakeDay)
    return assess(nights, latest: aggregation.latest(in: usable), using: aggregation)
  }

  private func sleepReadings(
    _ samples: [SourcedHealthSample<HeartRateVariabilitySample>], asleepByWakeDay: [Date: [DateInterval]]
  ) -> [Date: [SourcedHealthSample<HeartRateVariabilitySample>]] {
    guard !asleepByWakeDay.isEmpty else {
      return [:]
    }
    // Walk disjoint sleep intervals and measurements once, including the evening before the first wake day.
    let ordered = samples.sorted { $0.sample.date > $1.sample.date }
    var index = 0
    var nights: [Date: [SourcedHealthSample<HeartRateVariabilitySample>]] = [:]
    for day in asleepByWakeDay.keys.sorted(by: >) where day <= todayStart {
      for interval in asleepByWakeDay[day, default: []].reversed() where interval.end <= queryInterval.end {
        while index < ordered.count {
          let reading = ordered[index]
          let end = reading.sample.date
          guard end >= interval.start else {
            break
          }
          index += 1
          // A positive recording can end at wake-up. A zero-duration point uses [start, end).
          guard end <= interval.end, reading.duration <= end.timeIntervalSince(interval.start),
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
    _ days: [Date: [SourcedHealthSample<Sample>]], latest: SourcedHealthSample<Sample>?,
    using aggregation: AggregateComparableHealthReadings<Sample>
  ) -> Reading<Sample> {
    let recent = latest.flatMap { $0.sample[keyPath: aggregation.date] >= recentStart ? $0.sample : nil }
    // Only a reading eligible for this comparison may change its reference device or duration.
    guard let newestDay = days.keys.max(), let readings = days[newestDay],
          let reference = aggregation.latest(in: readings)
    else {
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
    let todayValue = dailyValues[todayStart]
    let baseline = baseline(for: dailyValues, recording: recording)
    let status = Self.status(for: todayValue, baseline: baseline?.range)
    let assessment = TodayBaselineAssessment(
      todayValue: todayValue, status: status, window: baseline?.window, baselineMedian: baseline?.range.median
    )
    return Reading(latest: recent, assessment: assessment, baseline: baseline, dailyValues: dailyValues)
  }

  private func baseline(
    for dailyValues: [Date: Double],
    recording: ComparableHealthReference
  ) -> PersonalHealthBaseline? {
    for window in PersonalHealthBaseline.Window.allCases {
      guard let history = window.history(before: todayStart, calendar: calendar) else {
        continue
      }
      let values = dailyValues.compactMap { day, value in
        history.halfOpenRange.contains(day) ? value : nil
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
