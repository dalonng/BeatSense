import Foundation

/// Only the HealthKit adapter interprets the archived anchor. Its predicate must remain stable across reads.
public struct HealthMeasurementCursor: Equatable, Sendable {
  public let anchor: Data
  public let predicateStart: Date
  public let window: DateInterval

  public init(anchor: Data, predicateStart: Date, window: DateInterval) {
    self.anchor = anchor
    self.predicateStart = predicateStart
    self.window = window
  }
}

public struct HealthMeasurementChanges: Sendable {
  public enum Scope: Sendable {
    case fullWindow
    /// Replacing a series removes all of its previous ordinals, including entries no longer returned.
    case incremental(replacedParents: Set<UUID>)
  }

  public let scope: Scope
  public let measurements: [HealthMeasurement]
  public let cursor: HealthMeasurementCursor?
  /// Intermediate pages are durable checkpoints, never a complete chart or baseline.
  public let hasMore: Bool

  public init(
    scope: Scope,
    measurements: [HealthMeasurement],
    cursor: HealthMeasurementCursor?,
    hasMore: Bool = false
  ) {
    self.scope = scope
    self.measurements = measurements
    self.cursor = cursor
    self.hasMore = hasMore
  }
}
