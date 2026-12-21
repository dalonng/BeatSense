import Foundation

/// National Sleep Foundation daily ranges, reaffirmed in 2026.
/// https://www.thensf.org/sleep-duration-recommendations/
public struct SleepDurationRecommendation: Hashable, Sendable {
  public enum Age: Hashable, Sendable {
    case months(ClosedRange<Int>)
    case years(ClosedRange<Int>)
    case yearsAndOlder(Int)

    func contains(months: Int) -> Bool {
      switch self {
      case let .months(range): range.contains(months)
      case let .years(range): range.contains(months / 12)
      case let .yearsAndOlder(years): months / 12 >= years
      }
    }
  }

  public enum Position: Sendable {
    case below, within, above
  }

  public let age: Age
  public let hours: ClosedRange<Int>

  public static let adult = Self(age: .years(26 ... 64), hours: 7 ... 9)
  public static let all = [
    Self(age: .months(0 ... 3), hours: 14 ... 17),
    Self(age: .months(4 ... 11), hours: 12 ... 15),
    Self(age: .years(1 ... 2), hours: 11 ... 14),
    Self(age: .years(3 ... 5), hours: 10 ... 13),
    Self(age: .years(6 ... 13), hours: 9 ... 11),
    Self(age: .years(14 ... 17), hours: 8 ... 10),
    Self(age: .years(18 ... 25), hours: 7 ... 9),
    adult,
    Self(age: .yearsAndOlder(65), hours: 7 ... 8),
  ]

  public static func matching(ageInMonths: Int) -> Self? {
    all.first { $0.age.contains(months: ageInMonths) }
  }

  /// Compare the recorded time asleep, excluding awake intervals and gaps.
  public func position(for summary: SleepSummary) -> Position {
    let seconds = summary.asleepDuration
    if seconds < Double(hours.lowerBound * 3600) {
      return .below
    }
    return seconds > Double(hours.upperBound * 3600) ? .above : .within
  }
}
