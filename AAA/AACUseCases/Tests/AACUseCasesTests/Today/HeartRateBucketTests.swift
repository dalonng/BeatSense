@testable import AACUseCases
import AANModels
import Foundation
import Testing

struct HeartRateBucketTests {
  @Test func `fractional and extreme rates fit all thirteen buckets without integer overflow`() throws {
    let start = Date(timeIntervalSinceReferenceDate: 0)
    var summary = HeartRateSummaryAccumulator(interval: DateInterval(start: start, duration: 60))
    let rates: [Double] = [
      .nan,
      -.infinity,
      .infinity,
      -.greatestFiniteMagnitude,
      0,
      0.25,
      239.99,
      .greatestFiniteMagnitude,
    ]
    for value in rates {
      summary.add(beatsPerMinute: value, date: start)
    }
    for lower in stride(from: 20, through: 240, by: 20) {
      summary.add(beatsPerMinute: Double(lower), date: start)
    }
    let result = try #require(summary.summary)
    #expect(result.sampleCount == 15)
    try #require(result.buckets.count == 13)
    #expect(result.buckets.first == .init(lowerBoundBPM: 0, upperBoundBPM: 20, count: 1))
    #expect(result.buckets[11] == .init(lowerBoundBPM: 220, upperBoundBPM: 240, count: 2))
    #expect(result.buckets.last == .init(lowerBoundBPM: 240, upperBoundBPM: nil, count: 2))
  }
}
