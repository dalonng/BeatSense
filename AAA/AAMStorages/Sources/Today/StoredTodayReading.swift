import AANModels
import Foundation

/// A disposable projection of card values only. Never encode sample identifiers, sessions or view state.
enum StoredTodayReading: Codable, Equatable {
  struct Sample: Codable, Equatable {
    let value: Double
    let date: Date

    func valid(in interval: DateInterval) -> Bool {
      value.isFinite && date >= interval.start && date < interval.end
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

    var status: TodayBaselineAssessment.Status {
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
  case baseline(Sample?, Double?, Comparison)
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
        assessment.todayValue, Comparison(assessment.status)
      )
    case let .heartRateVariability(sample, assessment):
      self = .baseline(
        sample.map { Sample(value: $0.sdnnMilliseconds, date: $0.date) },
        assessment.todayValue, Comparison(assessment.status)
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
      guard metric == .bloodOxygen, sample.valid(in: interval), (0 ... 1).contains(sample.value) else {
        return nil
      }
      return .bloodOxygen(.init(saturation: sample.value, date: sample.date))
    case let .respiratoryRateAverage(day, value):
      guard metric == .respiratoryRate, day == dayStart, value.isFinite, value > 0 else {
        return nil
      }
      return .respiratoryRateAverage(.init(day: day, value: value))
    case let .baseline(sample, todayValue, comparison):
      return baselineReading(for: metric, in: interval, sample: sample, todayValue: todayValue, comparison: comparison)
    case let .heart(sample, average, minimum, maximum, buckets):
      guard metric == .heartRate, sample.valid(in: interval),
            minimum > 0, maximum.isFinite, minimum <= average, average <= maximum,
            minimum <= sample.value, sample.value <= maximum, !buckets.isEmpty, buckets.count <= 13,
            Set(buckets.map(\.lower)).count == buckets.count,
            buckets.allSatisfy({ bucket in
              (0 ... 240).contains(bucket.lower) && bucket.lower.isMultiple(of: 20) &&
                bucket.upper == (bucket.lower == 240 ? nil : bucket.lower + 20) &&
                bucket.count > 0 && bucket.count <= Int.max / buckets.count
            })
      else {
        return nil
      }
      return .heartRate(.init(
        latest: .init(beatsPerMinute: sample.value, date: sample.date),
        averageBPM: average, minimumBPM: minimum, maximumBPM: maximum,
        buckets: buckets.map { .init(lowerBoundBPM: $0.lower, upperBoundBPM: $0.upper, count: $0.count) }
      ))
    }
  }

  private func baselineReading(
    for metric: TodayHealthMetric, in interval: DateInterval,
    sample: Sample?, todayValue: Double?, comparison: Comparison
  ) -> TodayHealthReading? {
    if let sample, !sample.valid(in: interval) || sample.value < 0 {
      return nil
    }
    if let todayValue, !todayValue.isFinite || todayValue < 0 {
      return nil
    }
    let assessment = TodayBaselineAssessment(todayValue: todayValue, status: comparison.status)
    if case let .compared(difference, _) = assessment.status, !difference.isFinite {
      return nil
    }
    switch metric {
    case .restingHeartRate where sample?.value != 0:
      return .restingHeartRate(
        sample.map { RestingHeartRateSample(beatsPerMinute: $0.value, date: $0.date) }, assessment: assessment
      )
    case .heartRateVariability:
      return .heartRateVariability(
        sample.map { HeartRateVariabilitySample(sdnnMilliseconds: $0.value, date: $0.date) }, assessment: assessment
      )
    default: return nil
    }
  }
}
