import Foundation

/// Each affected day includes all visible effort intervals, including overlaps with unchanged samples.
public struct PhysicalEffortChanges: Sendable {
  public let scope: LongevityDailyScope
  public let samples: [PhysicalEffortSample]
  public let cursor: HealthMeasurementCursor?

  public init(scope: LongevityDailyScope, samples: [PhysicalEffortSample], cursor: HealthMeasurementCursor?) {
    self.scope = scope
    self.samples = samples
    self.cursor = cursor
  }
}
