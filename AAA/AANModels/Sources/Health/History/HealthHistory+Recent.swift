import Foundation

public extension HealthHistory {
  /// The oldest of the 30 local wake days shown in Trends.
  static func trendStart(at now: Date, calendar: Calendar) -> Date? {
    calendar.date(byAdding: .day, value: -29, to: calendar.startOfDay(for: now)).map { calendar.startOfDay(for: $0) }
  }

  /// Today's rolling window starts seven calendar days ago at the same local time.
  static func recentReadingStart(at now: Date, calendar: Calendar) -> Date? {
    calendar.date(byAdding: .day, value: -7, to: now)
  }
}
