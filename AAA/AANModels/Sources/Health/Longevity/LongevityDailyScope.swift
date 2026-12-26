import Foundation

/// A changed day replaces its entire previous value, even if it no longer has a reading.
public enum LongevityDailyScope: Equatable, Sendable {
  case fullWindow
  case incremental(days: Set<Date>)
}
