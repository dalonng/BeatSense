public struct HealthReferenceRange: Equatable, Sendable {
  public enum Position: Sendable {
    case below, within, above
  }

  public let metric: TodayHealthMetric
  public let bounds: ClosedRange<Int>
  public let source: HealthReferenceSource

  public init(metric: TodayHealthMetric, bounds: ClosedRange<Int>, source: HealthReferenceSource) {
    self.metric = metric
    self.bounds = bounds
    self.source = source
  }

  /// Match the displayed precision. Oxygen is stored as a fraction and compared as a percentage.
  public func position(for value: Double) -> Position? {
    guard metric.isValidMeasurementValue(value) else {
      return nil
    }
    let tenths: Double
    switch metric {
    case .bloodOxygen: tenths = (value * 1000).rounded(.toNearestOrEven)
    case .respiratoryRate: tenths = (value * 10).rounded(.toNearestOrEven)
    case .heartRate, .restingHeartRate, .heartRateVariability, .vo2Max:
      // The resting heart rate range is educational. Its status uses the personal baseline.
      return nil
    }
    if tenths < Double(bounds.lowerBound) * 10 {
      return .below
    }
    return tenths > Double(bounds.upperBound) * 10 ? .above : .within
  }
}
