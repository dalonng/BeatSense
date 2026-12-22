import HealthKit

public enum AppleHealthReadScope: Sendable {
  case heartRate
  case measurements
  case sleep
  case samples
  case dateOfBirth
  case longevityProfile
  case physicalEffort
  /// Onboarding only. The two Longevity requests each require a separate user action.
  case all

  /// Types for the authorization sheet, including optional characteristics.
  public var readTypes: Set<HKObjectType> {
    switch self {
    case .heartRate: [HealthKitTypes.heartRate]
    case .measurements: HealthKitTypes.historyMeasurements
    case .sleep: [HealthKitTypes.sleepAnalysis]
    case .samples: HealthKitTypes.historySamples
    case .dateOfBirth: [HealthKitTypes.dateOfBirth]
    case .longevityProfile: [HealthKitTypes.dateOfBirth, HealthKitTypes.biologicalSex]
    case .physicalEffort: [HealthKitTypes.physicalEffort]
    case .all: Self.samples.readTypes.union(Self.dateOfBirth.readTypes)
    }
  }
}
