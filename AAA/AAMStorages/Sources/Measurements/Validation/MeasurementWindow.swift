import AANModels
import AARFoundation
import Foundation

struct MeasurementWindow: Sendable {
  let metric: TodayHealthMetric
  let interval: DateInterval

  init(metric: TodayHealthMetric, interval: DateInterval) throws {
    try Task.checkCancellation()
    guard interval.hasFiniteBounds, interval.duration >= 0 else {
      throw HealthMeasurementStore.StoreError.invalidInterval
    }
    self.metric = metric
    self.interval = interval
  }

  func validate(_ reading: HealthMeasurement) throws {
    let duration = reading.endDate.timeIntervalSince(reading.startDate)
    guard reading.metric == metric, reading.ordinal >= 0, duration.isFinite, duration >= 0,
          interval.halfOpenRange.contains(reading.endDate), metric.isValidMeasurementValue(reading.value)
    else {
      throw HealthMeasurementStore.StoreError.invalidMeasurement
    }
  }
}
