import AANModels
import HealthKit

/// HealthKit types supported by BeatSense.
public enum HealthKitTypes {
  public static let heartRate = HKQuantityType(.heartRate)
  public static let restingHeartRate = HKQuantityType(.restingHeartRate)
  public static let walkingHeartRateAverage = HKQuantityType(.walkingHeartRateAverage)
  public static let heartRateVariabilitySDNN = HKQuantityType(.heartRateVariabilitySDNN)
  public static let heartRateRecoveryOneMinute = HKQuantityType(.heartRateRecoveryOneMinute)
  public static let sleepAnalysis = HKCategoryType(.sleepAnalysis)
  public static let dateOfBirth = HKCharacteristicType(.dateOfBirth)
  static let biologicalSex = HKCharacteristicType(.biologicalSex)
  static let physicalEffort = HKQuantityType(.physicalEffort)

  public static let heartRateTypes: Set<HKQuantityType> = [
    heartRate, restingHeartRate, walkingHeartRateAverage, heartRateVariabilitySDNN, heartRateRecoveryOneMinute,
  ]

  /// Quantitative types requested by the Today and Trends screens.
  public static let historyMeasurements: Set<HKSampleType> = Set(TodayHealthMetric.allCases.map(quantityType(for:)))
  /// Only samples can establish visibility or have a limited authorization window.
  static let historySamples = historyMeasurements.union([sleepAnalysis])

  /// Full type catalog. Permission requests use the narrower AppleHealthReadScope sets.
  public static let measurements = historyMeasurements.union(heartRateTypes).union([physicalEffort])
  public static let all = (measurements as Set<HKObjectType>).union([sleepAnalysis, dateOfBirth, biologicalSex])

  public static func quantityType(for metric: TodayHealthMetric) -> HKQuantityType {
    switch metric {
    case .heartRate: heartRate
    case .bloodOxygen: HKQuantityType(.oxygenSaturation)
    case .respiratoryRate: HKQuantityType(.respiratoryRate)
    case .restingHeartRate: restingHeartRate
    case .heartRateVariability: heartRateVariabilitySDNN
    case .vo2Max: HKQuantityType(.vo2Max)
    }
  }
}
