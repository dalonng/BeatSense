import AANModels
import SwiftUI

/// Card identity is independent of the sample type. Sleep heart rate uses the heart rate unit
/// but has its own appearance and baseline, and never requests a second HealthKit stream.
public enum HealthCardMetric: Hashable, Sendable {
  case measurement(TodayHealthMetric)
  case sleepHeartRate

  public var valueMetric: TodayHealthMetric {
    switch self {
    case let .measurement(metric): metric
    case .sleepHeartRate: .heartRate
    }
  }

  public var titleSystemImage: String {
    switch self {
    case let .measurement(metric): metric.titleSystemImage
    case .sleepHeartRate: "moon.stars.fill"
    }
  }

  public var tintColor: Color {
    switch self {
    case let .measurement(metric): metric.tintColor
    case .sleepHeartRate: .indigo
    }
  }

  public var usesSleepMedian: Bool {
    self == .sleepHeartRate || self == .measurement(.heartRateVariability)
  }

  public var supportsBaseline: Bool {
    usesSleepMedian || self == .measurement(.restingHeartRate) || self == .measurement(.vo2Max)
  }
}
