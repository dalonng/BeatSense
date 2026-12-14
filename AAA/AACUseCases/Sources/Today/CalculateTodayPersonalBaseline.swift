import AANModels
import Foundation

public struct TodayBaselineAssessment: Equatable, Sendable {
  public enum Position: Equatable, Sendable {
    case belowRange
    case withinRange
    case aboveRange
  }

  public enum Status: Equatable, Sendable {
    case building
    case noCurrentReading
    case compared(difference: Double, position: Position)
  }

  public let todayValue: Double?
  public let status: Status
}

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
    let todayStart = calendar.startOfDay(for: recentInterval.end)
    guard let historyStart = calendar.date(byAdding: .day, value: -PersonalHealthBaseline.historyDays, to: todayStart)
    else {
      return nil
    }
    queryInterval = DateInterval(start: calendar.startOfDay(for: historyStart), end: recentInterval.end)
    self.calendar = calendar
    self.todayStart = todayStart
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
      return end >= queryInterval.start && end < queryInterval.end && aggregation.isUsable($0)
    }
    guard let reference = aggregation.latest(in: usable) else {
      return Reading(latest: nil, assessment: .init(todayValue: nil, status: .building), baseline: nil)
    }

    let referenceDate = reference.sample[keyPath: date]
    let latestReference = aggregation.reference(for: reference)
    let comparison = if aggregation.method == .medianInComparablePeriod {
      hrvReference(for: latestReference, in: usable, using: aggregation)
    } else {
      latestReference
    }
    let comparable = usable.filter { aggregation.isComparable($0, to: comparison) }
    var daily = Dictionary(grouping: comparable) { calendar.startOfDay(for: $0.sample[keyPath: date]) }
      .compactMapValues { aggregation.dailyValue(in: $0) }

    let todayValue = daily.removeValue(forKey: todayStart)
    let baseline = Self.baseline(for: daily.values.sorted()).map { range in
      PersonalHealthBaseline(
        range: range, history: DateInterval(start: queryInterval.start, end: todayStart),
        timeZone: calendar.timeZone, calculatedAt: queryInterval.end, validDays: daily.count,
        sourceIdentifier: comparison.sourceIdentifier, deviceIdentifier: comparison.deviceIdentifier,
        period: comparison.period, recordingDuration: comparison.duration
      )
    }
    let status = Self.status(for: todayValue, baseline: baseline?.range)
    let latest = referenceDate >= recentStart ? reference.sample : nil
    return Reading(latest: latest, assessment: .init(todayValue: todayValue, status: status), baseline: baseline)
  }

  private func hrvReference<Sample: Sendable>(
    for latest: ComparableHealthReference,
    in usable: [SourcedHealthSample<Sample>],
    using aggregation: AggregateComparableHealthReadings<Sample>
  ) -> ComparableHealthReference {
    var daysByPeriod = Array(repeating: Set<Date>(), count: 12)
    for reading in usable {
      let end = reading.sample[keyPath: aggregation.date]
      guard end < todayStart else {
        continue
      }
      let day = calendar.startOfDay(for: end)
      if aggregation.matchesRecording(reading, to: latest) {
        daysByPeriod[aggregation.period(for: reading)].insert(day)
      }
    }

    // Count each historical day once. Iterating in clock order makes ties deterministic.
    var comparison = latest
    var bestCoverage = 0
    for (period, days) in daysByPeriod.enumerated() where days.count > bestCoverage {
      comparison.period = period
      bestCoverage = days.count
    }
    return comparison
  }

  private static func baseline(for values: [Double]) -> HealthBaselineRange? {
    guard values.count >= PersonalHealthBaseline.minimumValidDays,
          let lower = healthPercentile(0.1, of: values),
          let median = healthPercentile(0.5, of: values),
          let upper = healthPercentile(0.9, of: values)
    else {
      return nil
    }
    return HealthBaselineRange(lowerBound: lower, median: median, upperBound: upper)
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
