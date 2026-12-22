import Foundation

/// A range derived from completed local days and the recording conditions used for comparison.
public struct PersonalHealthBaseline: Equatable, Sendable {
  public enum Window: Int, CaseIterable, Sendable {
    case fourWeeks = 28
    case twoWeeks = 14
    case oneWeek = 7
    case ninetyDays = 90

    /// Heart rate and HRV try completed days in descending order. VO₂ Max has a separate fixed window.
    public static let adaptive: [Self] = [.fourWeeks, .twoWeeks, .oneWeek]

    public var minimumValidDays: Int {
      switch self {
      case .fourWeeks: 21
      case .twoWeeks: 10
      case .oneWeek, .ninetyDays: 5
      }
    }

    public func history(before date: Date, calendar: Calendar) -> DateInterval? {
      // Sparse VO₂ Max readings use the verified import, excluding the last measurement day in aggregation.
      if self == .ninetyDays {
        return HealthHistory.interval(through: date, calendar: calendar)
      }
      let end = calendar.startOfDay(for: date)
      guard let start = calendar.date(byAdding: .day, value: -rawValue, to: end) else {
        return nil
      }
      return DateInterval(start: calendar.startOfDay(for: start), end: end)
    }
  }

  /// Derive the window from the stored local boundaries. Elapsed hours vary across DST transitions.
  public var window: Window? {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = timeZone
    return Window.allCases.first { $0.history(before: history.end, calendar: calendar) == history }
  }

  public let range: HealthBaselineRange
  public let history: DateInterval
  public let timeZone: TimeZone
  public let calculatedAt: Date
  public let validDays: Int
  public let sourceIdentifier: String
  public let deviceIdentifier: String?
  /// HRV compares recordings of similar duration during the main sleep.
  public let recordingDuration: TimeInterval?

  public init(
    range: HealthBaselineRange,
    history: DateInterval,
    timeZone: TimeZone,
    calculatedAt: Date,
    validDays: Int,
    sourceIdentifier: String,
    deviceIdentifier: String?,
    recordingDuration: TimeInterval?
  ) {
    self.range = range
    self.history = history
    self.timeZone = timeZone
    self.calculatedAt = calculatedAt
    self.validDays = validDays
    self.sourceIdentifier = sourceIdentifier
    self.deviceIdentifier = deviceIdentifier
    self.recordingDuration = recordingDuration
  }
}
