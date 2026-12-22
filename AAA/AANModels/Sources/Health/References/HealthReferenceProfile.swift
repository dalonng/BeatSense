import Foundation

public struct HealthReferenceSource: Equatable, Sendable {
  public let url: URL
  public let version: Int

  public init(url: URL, version: Int) {
    self.url = url
    self.version = version
  }
}

/// Static guidance shared by all windows. No personalized assessment or age is stored here.
public struct HealthReferenceProfile: Equatable, Sendable {
  private let ranges: [HealthReferenceRange]
  public let sleep: SleepDurationRecommendations?

  public init(ranges: [HealthReferenceRange] = [], sleep: SleepDurationRecommendations? = nil) {
    self.ranges = ranges
    self.sleep = sleep
  }

  public subscript(_ metric: TodayHealthMetric) -> HealthReferenceRange? {
    ranges.first { $0.metric == metric }
  }
}
