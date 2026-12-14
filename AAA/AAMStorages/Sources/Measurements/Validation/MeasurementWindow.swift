import AANModels
import Foundation

struct MeasurementWindow: Sendable {
  let metric: TodayHealthMetric
  let interval: DateInterval

  init(metric: TodayHealthMetric, interval: DateInterval) throws {
    try Task.checkCancellation()
    guard interval.start.timeIntervalSinceReferenceDate.isFinite, interval.end.timeIntervalSinceReferenceDate.isFinite,
          interval.duration.isFinite, interval.duration >= 0
    else {
      throw HealthMeasurementStore.StoreError.invalidInterval
    }
    self.metric = metric
    self.interval = interval
  }

  func validate(_ reading: HealthMeasurement) throws {
    let duration = reading.endDate.timeIntervalSince(reading.startDate)
    guard reading.metric == metric, reading.ordinal >= 0, duration.isFinite, duration >= 0,
          reading.endDate >= interval.start, reading.endDate < interval.end, reading.hasValidValue
    else {
      throw HealthMeasurementStore.StoreError.invalidMeasurement
    }
  }
}

private extension HealthMeasurement {
  var hasValidValue: Bool {
    guard value.isFinite else {
      return false
    }
    switch metric {
    case .heartRate, .restingHeartRate, .respiratoryRate: return value > 0
    case .heartRateVariability: return value >= 0
    case .bloodOxygen: return (0 ... 1).contains(value)
    }
  }
}
