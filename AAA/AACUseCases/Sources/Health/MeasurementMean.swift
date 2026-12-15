/// An arithmetic mean of equally weighted measurements. Keep full precision until presentation.
struct MeasurementMean: Sendable {
  private var count = 0
  private var mean = 0.0

  var value: Double? {
    count == 0 ? nil : mean
  }

  mutating func add(_ value: Double) {
    count += 1
    mean += (value - mean) / Double(count)
  }
}
