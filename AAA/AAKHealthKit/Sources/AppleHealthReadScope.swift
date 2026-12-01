import HealthKit

public enum AppleHealthReadScope: Sendable {
  case heartRate
  case measurements
  case sleep
  case all

  /// Sample types read by the features in this scope.
  public var readTypes: Set<HKSampleType> {
    switch self {
    case .heartRate: [HealthKitTypes.heartRate]
    case .measurements: HealthKitTypes.historyMeasurements
    case .sleep: [HealthKitTypes.sleepAnalysis]
    case .all: Self.measurements.readTypes.union(Self.sleep.readTypes)
    }
  }
}
