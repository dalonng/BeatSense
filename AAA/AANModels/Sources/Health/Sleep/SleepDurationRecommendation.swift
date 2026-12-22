import Foundation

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

  public init(age: Age, hours: ClosedRange<Int>) {
    self.age = age
    self.hours = hours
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

public struct SleepDurationRecommendations: Equatable, Sendable {
  public let all: [SleepDurationRecommendation]
  public let adult: SleepDurationRecommendation
  public let source: HealthReferenceSource

  public init(all: [SleepDurationRecommendation], adult: SleepDurationRecommendation, source: HealthReferenceSource) {
    self.all = all
    self.adult = adult
    self.source = source
  }

  public func matching(ageInMonths: Int) -> SleepDurationRecommendation? {
    guard ageInMonths >= 0 else {
      return nil
    }
    return all.first { $0.age.contains(months: ageInMonths) }
  }
}
