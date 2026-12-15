import AANModels
import HealthKit

extension TodayHealthMetric {
  var healthKitUnit: HKUnit {
    switch self {
    case .heartRate, .respiratoryRate, .restingHeartRate: HKUnit.count().unitDivided(by: .minute())
    case .bloodOxygen: .percent()
    case .heartRateVariability: .secondUnit(with: .milli)
    }
  }
}
