public extension HeartRateSummary.Bucket {
  private static let widthBPM = 20
  private static let lastLowerBoundBPM = 240
  static let maximumBucketCount = lastLowerBoundBPM / widthBPM + 1

  static func lowerBound(for beatsPerMinute: Double) -> Int? {
    guard TodayHealthMetric.heartRate.isValidMeasurementValue(beatsPerMinute) else {
      return nil
    }
    // Clamp before converting to Int. The final bucket includes every rate from 240 BPM up.
    let bounded = min(beatsPerMinute, Double(lastLowerBoundBPM))
    return Int(bounded) / widthBPM * widthBPM
  }

  init?(lowerBoundBPM: Int, count: Int) {
    guard (0 ... Self.lastLowerBoundBPM).contains(lowerBoundBPM),
          lowerBoundBPM.isMultiple(of: Self.widthBPM), count > 0
    else {
      return nil
    }
    self.init(
      lowerBoundBPM: lowerBoundBPM,
      upperBoundBPM: lowerBoundBPM == Self.lastLowerBoundBPM ? nil : lowerBoundBPM + Self.widthBPM,
      count: count
    )
  }
}
