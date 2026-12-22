import AANModels
import Foundation

/// Selects compatible samples for Today's personal baselines and daily trend values.
struct AggregateComparableHealthReadings<Sample: Sendable> {
  enum Metric {
    case restingHeartRate
    case sleepHeartRate
    case heartRateVariability
    case vo2Max
  }

  let value: KeyPath<Sample, Double>
  let date: KeyPath<Sample, Date>
  let metric: Metric

  func isUsable(_ reading: SourcedHealthSample<Sample>) -> Bool {
    let measurement = reading.sample[keyPath: value]
    switch metric {
    case .restingHeartRate:
      return TodayHealthMetric.restingHeartRate.isValidMeasurementValue(measurement)
    case .vo2Max:
      return TodayHealthMetric.vo2Max.isValidMeasurementValue(measurement)
    case .sleepHeartRate:
      return TodayHealthMetric.heartRate.isValidMeasurementValue(measurement)
        && reading.duration.isFinite && reading.duration >= 0
    case .heartRateVariability:
      return TodayHealthMetric.heartRateVariability.isValidMeasurementValue(measurement)
        && reading.duration.isFinite && reading.duration >= 0
    }
  }

  func latest(in readings: [SourcedHealthSample<Sample>]) -> SourcedHealthSample<Sample>? {
    readings.max { $0.sample[keyPath: date] < $1.sample[keyPath: date] }
  }

  func reference(for reading: SourcedHealthSample<Sample>) -> ComparableHealthReference {
    ComparableHealthReference(
      sourceIdentifier: reading.sourceIdentifier,
      deviceIdentifier: reading.deviceIdentifier,
      duration: metric == .heartRateVariability ? reading.duration : nil
    )
  }

  func matchesRecording(_ reading: SourcedHealthSample<Sample>, to reference: ComparableHealthReference) -> Bool {
    guard reading.sourceIdentifier == reference.sourceIdentifier,
          reading.deviceIdentifier == reference.deviceIdentifier
    else {
      return false
    }
    switch metric {
    case .restingHeartRate, .sleepHeartRate, .vo2Max:
      return true
    case .heartRateVariability:
      guard let duration = reference.duration else {
        return false
      }
      // Missing duration metadata is only comparable to other missing durations.
      if duration == 0 || reading.duration == 0 {
        return reading.duration == duration
      }
      return abs(reading.duration - duration) <= 15
    }
  }

  func dailyValue(in readings: [SourcedHealthSample<Sample>]) -> Double? {
    switch metric {
    case .restingHeartRate, .vo2Max:
      latest(in: readings)?.sample[keyPath: value]
    case .sleepHeartRate, .heartRateVariability:
      healthPercentile(0.5, of: readings.map { $0.sample[keyPath: value] }.sorted())
    }
  }
}
