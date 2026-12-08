import AANModels
import Foundation

func measurement(
  _ metric: TodayHealthMetric,
  value: Double,
  date: Date,
  duration: TimeInterval = 0,
  source: String = "watch",
  device: String? = "device"
) -> HealthMeasurement {
  HealthMeasurement(
    metric: metric,
    healthKitUUID: UUID(),
    ordinal: 0,
    startDate: date.addingTimeInterval(-duration),
    endDate: date,
    value: value,
    sourceIdentifier: source,
    deviceIdentifier: device
  )
}
