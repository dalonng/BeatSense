import Foundation

extension Calendar {
  /// Step across the local wake-day boundary before rounding, including on 23- and 25-hour days.
  func startOfDay(before dayStart: Date) -> Date {
    startOfDay(for: dayStart.addingTimeInterval(-1))
  }
}
