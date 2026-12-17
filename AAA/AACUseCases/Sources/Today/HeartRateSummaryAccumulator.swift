import AANModels
import AARFoundation
import Foundation

struct HeartRateSummaryAccumulator {
  private let interval: DateInterval
  private(set) var earliest: Date?
  private var latest: HeartRateSample?
  private var mean = MeasurementMean()
  private var minimumBPM = Double.infinity
  private var maximumBPM = 0.0
  private var bucketCounts: [Int: Int] = [:]

  init(interval: DateInterval) {
    self.interval = interval
  }

  mutating func add(beatsPerMinute: Double, date: Date) {
    guard interval.halfOpenRange.contains(date),
          let bucketStart = HeartRateSummary.Bucket.lowerBound(for: beatsPerMinute)
    else {
      return
    }
    let sample = HeartRateSample(beatsPerMinute: beatsPerMinute, date: date)
    if latest.map({ date > $0.date }) ?? true {
      latest = sample
    }
    earliest = min(earliest ?? date, date)
    mean.add(beatsPerMinute)
    minimumBPM = min(minimumBPM, beatsPerMinute)
    maximumBPM = max(maximumBPM, beatsPerMinute)
    bucketCounts[bucketStart, default: 0] += 1
  }

  var summary: HeartRateSummary? {
    guard let latest, let averageBPM = mean.value else {
      return nil
    }
    var buckets: [HeartRateSummary.Bucket] = []
    for (start, count) in bucketCounts.sorted(by: { $0.key < $1.key }) {
      guard let bucket = HeartRateSummary.Bucket(lowerBoundBPM: start, count: count) else {
        return nil
      }
      buckets.append(bucket)
    }
    return HeartRateSummary(
      latest: latest,
      averageBPM: averageBPM,
      minimumBPM: minimumBPM,
      maximumBPM: maximumBPM,
      buckets: buckets
    )
  }
}
