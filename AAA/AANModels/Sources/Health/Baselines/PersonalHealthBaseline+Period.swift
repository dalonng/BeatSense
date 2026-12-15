import Foundation

public extension PersonalHealthBaseline {
  static let periodHours = 2
  static let periodCount = 24 / periodHours

  /// HRV comparisons follow the local clock, including on days when a clock hour repeats.
  static func period(for date: Date, calendar: Calendar) -> Int {
    calendar.component(.hour, from: date) / periodHours
  }
}
