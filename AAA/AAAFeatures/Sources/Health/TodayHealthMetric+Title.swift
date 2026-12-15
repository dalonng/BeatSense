import AANModels
import SwiftUI

extension TodayHealthMetric {
  var localizedTitle: LocalizedStringResource {
    switch self {
    case .heartRate: .todayHealthHeartRate
    case .bloodOxygen: .todayHealthBloodOxygen
    case .respiratoryRate: .todayHealthRespiratoryRate
    case .restingHeartRate: .todayHealthRestingHeartRate
    case .heartRateVariability: .todayHealthHeartRateVariability
    }
  }
}
