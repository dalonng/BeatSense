import AANModels
import HealthKit

/// HealthKit sample types supported by BeatSense.
public enum HealthKitTypes {
  public static let heartRate = HKQuantityType(.heartRate)
  public static let restingHeartRate = HKQuantityType(.restingHeartRate)
  public static let walkingHeartRateAverage = HKQuantityType(.walkingHeartRateAverage)
  public static let heartRateVariabilitySDNN = HKQuantityType(.heartRateVariabilitySDNN)
  public static let heartRateRecoveryOneMinute = HKQuantityType(.heartRateRecoveryOneMinute)
  public static let sleepAnalysis = HKCategoryType(.sleepAnalysis)

  public static let heartRateTypes: Set<HKQuantityType> = [
    heartRate, restingHeartRate, walkingHeartRateAverage, heartRateVariabilitySDNN, heartRateRecoveryOneMinute,
  ]

  /// Quantitative types requested by the Today and Trends screens.
  public static let historyMeasurements: Set<HKSampleType> = Set(TodayHealthMetric.allCases.map(quantityType(for:)))
  public static let measurements = historyMeasurements.union(heartRateTypes)
  public static let all = measurements.union([sleepAnalysis])

  public static func quantityType(for metric: TodayHealthMetric) -> HKQuantityType {
    switch metric {
    case .heartRate: heartRate
    case .bloodOxygen: HKQuantityType(.oxygenSaturation)
    case .respiratoryRate: HKQuantityType(.respiratoryRate)
    case .restingHeartRate: restingHeartRate
    case .heartRateVariability: heartRateVariabilitySDNN
    }
  }
}
