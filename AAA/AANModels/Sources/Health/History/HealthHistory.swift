import Foundation

/// Observer notifications carry only the affected scope. The repository reads the changes from its cursor.
public enum HealthChange: Hashable, Sendable {
  case measurement(TodayHealthMetric)
  case sleep
}

public enum HealthHistory {
  /// Today plus the preceding 89 local calendar days. Chart and baseline windows are independent.
  public static func interval(through now: Date, calendar: Calendar) -> DateInterval? {
    guard now.timeIntervalSinceReferenceDate.isFinite,
          let first = calendar.date(byAdding: .day, value: -89, to: calendar.startOfDay(for: now))
    else {
      return nil
    }
    return DateInterval(start: calendar.startOfDay(for: first), end: now)
  }
}
