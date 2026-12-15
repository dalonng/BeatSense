import AANModels

extension TodayHealthMetric {
  /// Storage validates the oxygen fraction on write. Projections keep all finite stored oxygen readings.
  func isUsableForProjection(_ value: Double) -> Bool {
    self == .bloodOxygen ? value.isFinite : isValidMeasurementValue(value)
  }
}
