import HealthKit

extension HealthKitRequest.Target {
  init(_ scope: AppleHealthReadScope) {
    self = switch scope {
    case .heartRate: .heartRate
    case .measurements: .measurements
    case .sleep: .sleep
    case .samples: .history
    case .dateOfBirth: .dateOfBirth
    case .longevityProfile: .longevityProfile
    case .physicalEffort: .physicalEffort
    case .all: .all
    }
  }

  /// The combined read-access probe sends one query for all history types.
  init(_ predicates: [HKSamplePredicate<some HKSample>]) {
    guard predicates.count == 1, let predicate = predicates.first else {
      self = .history
      return
    }
    self.init(predicate.sampleType)
  }

  init(_ type: HKSampleType) {
    self = switch type.identifier {
    case HKQuantityTypeIdentifier.heartRate.rawValue: .heartRate
    case HKQuantityTypeIdentifier.restingHeartRate.rawValue: .restingHeartRate
    case HKQuantityTypeIdentifier.heartRateVariabilitySDNN.rawValue: .heartRateVariability
    case HKQuantityTypeIdentifier.oxygenSaturation.rawValue: .bloodOxygen
    case HKQuantityTypeIdentifier.respiratoryRate.rawValue: .respiratoryRate
    case HKQuantityTypeIdentifier.vo2Max.rawValue: .vo2Max
    case HKQuantityTypeIdentifier.physicalEffort.rawValue: .physicalEffort
    case HKCategoryTypeIdentifier.sleepAnalysis.rawValue: .sleep
    default: .history
    }
  }
}
