import AAGComponents
import AANModels
import SwiftUI

extension HealthCardMetric {
  var localizedTitle: LocalizedStringResource {
    switch self {
    case let .measurement(metric): metric.localizedTitle
    case .sleepHeartRate: .todayHealthSleepHeartRate
    }
  }
}

extension TodayHealthMetric {
  var localizedTitle: LocalizedStringResource {
    switch self {
    case .heartRate: .todayHealthHeartRate
    case .bloodOxygen: .todayHealthBloodOxygen
    case .respiratoryRate: .todayHealthRespiratoryRate
    case .restingHeartRate: .todayHealthRestingHeartRate
    case .heartRateVariability: .todayHealthHeartRateVariability
    case .vo2Max: .todayHealthCardioFitness
    }
  }
}
