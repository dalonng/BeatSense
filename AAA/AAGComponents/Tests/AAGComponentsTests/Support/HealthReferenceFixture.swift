import AANModels
import Foundation
import Testing

func referenceSource() throws -> HealthReferenceSource {
  let url = try #require(URL(string: "https://example.org/reference"))
  return HealthReferenceSource(url: url, version: 1)
}

func referenceRange(_ metric: TodayHealthMetric, _ bounds: ClosedRange<Int>) throws -> HealthReferenceRange {
  try HealthReferenceRange(metric: metric, bounds: bounds, source: referenceSource())
}
