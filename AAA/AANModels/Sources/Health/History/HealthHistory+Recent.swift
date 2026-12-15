import Foundation

public extension HealthHistory {
  /// Today's rolling window starts seven calendar days ago at the same local time.
  static func recentReadingStart(at now: Date, calendar: Calendar) -> Date? {
    calendar.date(byAdding: .day, value: -7, to: now)
  }
}
