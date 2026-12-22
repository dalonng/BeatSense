import HealthKit

public enum AppleHealthReadScope: Sendable {
  case heartRate
  case measurements
  case sleep
  case samples
  case dateOfBirth
  case longevityProfile
  case physicalEffort
  /// Onboarding includes optional Longevity reads. Only `samples` determines access to the tabs.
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
    case .all:
      Self.samples.readTypes
        .union(Self.longevityProfile.readTypes)
        .union(Self.physicalEffort.readTypes)
    }
  }
}
