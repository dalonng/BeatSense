import Foundation

/// Immutable cutoff and calendar for one read, including any deferred reads of its projection.
public struct HealthDateContext: Equatable, Sendable {
  public struct Day: Equatable, Sendable {
    public let interval: DateInterval?
    public let calendar: Calendar

    /// Locale preferences such as the first weekday do not change daily health buckets.
    public static func == (lhs: Self, rhs: Self) -> Bool {
      lhs.interval == rhs.interval
        && lhs.calendar.identifier == rhs.calendar.identifier
        && lhs.calendar.timeZone.identifier == rhs.calendar.timeZone.identifier
    }
  }

  public let now: Date
  public let day: Day
  public var calendar: Calendar {
    day.calendar
  }

  public init(now: Date, calendar: Calendar) {
    self.now = now
    day = Day(interval: calendar.dateInterval(of: .day, for: now), calendar: calendar)
  }

  /// A rollback can leave verified readings in the future even within the same local day.
  /// Individual metrics still need to check sample expiry and source revisions.
  public func canReuseReadings(from previous: Self) -> Bool {
    day == previous.day && now >= previous.now
  }
}
