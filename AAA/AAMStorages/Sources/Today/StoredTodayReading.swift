import AANModels
import AARFoundation
import Foundation

/// A disposable projection of card values only. Never encode sample identifiers, sessions or view state.
enum StoredTodayReading: Codable, Equatable {
  struct Sample: Codable, Equatable {
    let value: Double
    let date: Date

    func valid(for metric: TodayHealthMetric, in interval: DateInterval) -> Bool {
      metric.isValidMeasurementValue(value) && interval.halfOpenRange.contains(date)
    }
  }

  struct Bucket: Codable, Equatable {
    let lower: Int
    let upper: Int?
    let count: Int
  }

  enum Comparison: Codable, Equatable {
    case building, missing
    case below(Double), within(Double), above(Double)

    init(_ status: TodayBaselineAssessment.Status) {
      switch status {
      case .building: self = .building
      case .noCurrentReading: self = .missing
      case let .compared(difference, position):
        self = switch position {
        case .belowRange: .below(difference)
        case .withinRange: .within(difference)
        case .aboveRange: .above(difference)
        }
      }
    }

    func assessment(
      for metric: TodayHealthMetric, todayValue: Double?, windowDays: Int?, median: Double?
    ) -> TodayBaselineAssessment? {
      if let median, !median.isFinite || median < 0 {
        return nil
      }
      if let todayValue, !todayValue.isFinite || todayValue < 0 {
        return nil
      }
      if case let .compared(difference, _) = status, !difference.isFinite {
        return nil
      }
      if self == .building {
        guard windowDays == nil, median == nil else {
          return nil
        }
        return TodayBaselineAssessment(todayValue: todayValue, status: status, window: nil)
      }
      // A legacy comparison has no window. Wait for verification instead of guessing the period.
      guard let windowDays, let window = PersonalHealthBaseline.Window(rawValue: windowDays),
            window.applies(to: metric)
      else {
        return nil
      }
      return TodayBaselineAssessment(todayValue: todayValue, status: status, window: window, baselineMedian: median)
    }

    private var status: TodayBaselineAssessment.Status {
      switch self {
      case .building: .building
      case .missing: .noCurrentReading
      case let .below(value): .compared(difference: value, position: .belowRange)
      case let .within(value): .compared(difference: value, position: .withinRange)
      case let .above(value): .compared(difference: value, position: .aboveRange)
      }
    }
  }

  case empty
  case latest(Sample)
  case respiratoryRateAverage(day: Date, value: Double)
  case baseline(Sample?, Double?, Comparison, windowDays: Int?, median: Double? = nil)
  case sleepHRV(Sample?, Double?, Comparison, windowDays: Int?, median: Double?)
  case heart(Sample, average: Double, minimum: Double, maximum: Double, buckets: [Bucket])

  init?(_ reading: TodayHealthReading) {
    switch reading {
    case .failed: return nil
    case .empty: self = .empty
    case let .bloodOxygen(value):
      self = .latest(Sample(value: value.saturation, date: value.date))
    case let .respiratoryRateAverage(average):
      self = .respiratoryRateAverage(day: average.day, value: average.value)
    case let .restingHeartRate(sample, assessment):
      self = .baseline(
        sample.map { Sample(value: $0.beatsPerMinute, date: $0.date) },
        assessment.todayValue, Comparison(assessment.status), windowDays: assessment.window?.rawValue,
        median: assessment.baselineMedian
      )
    case let .vo2Max(sample, assessment):
      self = .baseline(
        Sample(value: sample.millilitersPerKilogramPerMinute, date: sample.date),
        assessment.todayValue, Comparison(assessment.status), windowDays: assessment.window?.rawValue,
        median: assessment.baselineMedian
      )
    case let .heartRateVariability(sample, assessment):
      self = .sleepHRV(
        sample.map { Sample(value: $0.sdnnMilliseconds, date: $0.date) },
        assessment.todayValue, Comparison(assessment.status), windowDays: assessment.window?.rawValue,
        median: assessment.baselineMedian
      )
    case let .heartRate(summary):
      self = .heart(
        Sample(value: summary.latest.beatsPerMinute, date: summary.latest.date),
        average: summary.averageBPM, minimum: summary.minimumBPM, maximum: summary.maximumBPM,
        buckets: summary.buckets.map { Bucket(lower: $0.lowerBoundBPM, upper: $0.upperBoundBPM, count: $0.count) }
      )
    }
  }

  func reading(for metric: TodayHealthMetric, in interval: DateInterval, dayStart: Date) -> TodayHealthReading? {
    switch self {
    case .empty: return .empty
    case let .latest(sample):
      // Older previews used this case for a single respiratory reading. Only blood oxygen still uses it.
      guard metric == .bloodOxygen, sample.valid(for: metric, in: interval) else {
        return nil
      }
      return .bloodOxygen(.init(saturation: sample.value, date: sample.date))
    case let .respiratoryRateAverage(day, value):
      guard metric == .respiratoryRate, day == dayStart, metric.isValidMeasurementValue(value) else {
        return nil
      }
      return .respiratoryRateAverage(.init(day: day, value: value))
    case let .baseline(sample, todayValue, comparison, windowDays, median)
      where metric == .restingHeartRate || metric == .vo2Max,
         let .sleepHRV(sample, todayValue, comparison, windowDays, median) where metric == .heartRateVariability:
      guard let assessment = comparison.assessment(
        for: metric, todayValue: todayValue, windowDays: windowDays, median: median
      ) else {
        return nil
      }
      return baselineReading(for: metric, in: interval, sample: sample, assessment: assessment)
    case .baseline, .sleepHRV:
      // Legacy HRV previews used .baseline for the clock-based median. Never relabel them as sleep.
      return nil
    case let .heart(sample, average, minimum, maximum, buckets):
      guard metric == .heartRate, sample.valid(for: metric, in: interval),
            minimum > 0, maximum.isFinite, minimum <= average, average <= maximum,
            minimum <= sample.value, sample.value <= maximum, let validated = Self.validatedBuckets(buckets)
      else {
        return nil
      }
      return .heartRate(.init(
        latest: .init(beatsPerMinute: sample.value, date: sample.date),
        averageBPM: average, minimumBPM: minimum, maximumBPM: maximum, buckets: validated
      ))
    }
  }

  private static func validatedBuckets(_ stored: [Bucket]) -> [HeartRateSummary.Bucket]? {
    guard !stored.isEmpty, stored.count <= HeartRateSummary.Bucket.maximumBucketCount,
          Set(stored.map(\.lower)).count == stored.count
    else {
      return nil
    }
    var buckets: [HeartRateSummary.Bucket] = []
    for entry in stored {
      guard entry.count <= Int.max / stored.count,
            let bucket = HeartRateSummary.Bucket(lowerBoundBPM: entry.lower, count: entry.count),
            bucket.upperBoundBPM == entry.upper
      else {
        return nil
      }
      buckets.append(bucket)
    }
    return buckets
  }

  private func baselineReading(
    for metric: TodayHealthMetric, in interval: DateInterval,
    sample: Sample?, assessment: TodayBaselineAssessment
  ) -> TodayHealthReading? {
    if let sample, !sample.valid(for: metric, in: interval) {
      return nil
    }
    switch metric {
    case .restingHeartRate:
      return .restingHeartRate(
        sample.map { RestingHeartRateSample(beatsPerMinute: $0.value, date: $0.date) }, assessment: assessment
      )
    case .heartRateVariability:
      return .heartRateVariability(
        sample.map { HeartRateVariabilitySample(sdnnMilliseconds: $0.value, date: $0.date) }, assessment: assessment
      )
    case .vo2Max:
      guard let sample, assessment.todayValue == sample.value else {
        return nil
      }
      switch assessment.status {
      case .building: break
      case .noCurrentReading: return nil
      case let .compared(difference, _):
        guard let median = assessment.baselineMedian, metric.isValidMeasurementValue(median),
              difference == sample.value - median
        else {
          return nil
        }
      }
      return .vo2Max(
        .init(millilitersPerKilogramPerMinute: sample.value, date: sample.date), assessment: assessment
      )
    default: return nil
    }
  }
}
