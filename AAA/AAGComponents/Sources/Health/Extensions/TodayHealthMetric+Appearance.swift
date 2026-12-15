import AANModels
import SwiftUI

public extension TodayHealthMetric {
  var titleSystemImage: String {
    switch self {
    case .heartRate: "heart.fill"
    case .bloodOxygen: "drop.fill"
    case .respiratoryRate: "lungs.fill"
    case .restingHeartRate: "heart.circle.fill"
    case .heartRateVariability: "waveform.path.ecg"
    }
  }

  var tintColor: Color {
    switch self {
    case .heartRate: .red
    case .bloodOxygen: .blue
    case .respiratoryRate: .teal
    case .restingHeartRate: .orange
    case .heartRateVariability: .purple
    }
  }
}
