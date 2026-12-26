import Foundation

/// Complete measurements for the window or the affected local days, newest first.
public struct LongevityMeasurementChanges: Sendable {
  public let scope: LongevityDailyScope
  public let measurements: [HealthMeasurement]
  public let cursor: HealthMeasurementCursor?

  public init(scope: LongevityDailyScope, measurements: [HealthMeasurement], cursor: HealthMeasurementCursor?) {
    self.scope = scope
    self.measurements = measurements
    self.cursor = cursor
  }
}
