import Foundation

public struct LongevitySleepDay: Sendable, Equatable {
  /// Time asleep in seconds.
  public let duration: TimeInterval
  /// Local wall-clock seconds since midnight, independent of daylight saving offsets.
  public let midpoint: TimeInterval

  public init(duration: TimeInterval, midpoint: TimeInterval) {
    self.duration = duration
    self.midpoint = midpoint
  }
}

/// Both sleep trends use the same wake days and deletion index.
public struct LongevitySleepCache: Sendable, Equatable {
  public let daily: [Date: LongevitySleepDay]
  public let cursor: SleepHistoryCursor
  public let calendarIdentifier: String

  public init(daily: [Date: LongevitySleepDay], cursor: SleepHistoryCursor, calendarIdentifier: String) {
    self.daily = daily
    self.cursor = cursor
    self.calendarIdentifier = calendarIdentifier
  }
}
