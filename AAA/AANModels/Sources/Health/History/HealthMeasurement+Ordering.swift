import Foundation

public extension HealthMeasurement {
  /// Ties use the parent sample and entry ordinal so imports and reads agree on the latest measurement.
  static let newestFirst: [SortDescriptor<HealthMeasurement>] = [
    SortDescriptor(\.endDate, order: .reverse),
    SortDescriptor(\.healthKitUUID),
    SortDescriptor(\.ordinal),
  ]
}
