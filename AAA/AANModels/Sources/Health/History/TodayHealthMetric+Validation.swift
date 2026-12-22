public extension TodayHealthMetric {
  /// Blood oxygen is a fraction. An SDNN measurement can be zero even when a heart rate cannot.
  func isValidMeasurementValue(_ value: Double) -> Bool {
    guard value.isFinite else {
      return false
    }
    switch self {
    case .heartRate, .restingHeartRate, .respiratoryRate, .vo2Max: return value > 0
    case .heartRateVariability: return value >= 0
    case .bloodOxygen: return (0 ... 1).contains(value)
    }
  }
}
