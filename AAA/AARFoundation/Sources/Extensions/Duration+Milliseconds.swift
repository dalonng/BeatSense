import Foundation

public extension Duration {
  /// Keep fractional milliseconds so callers can choose their own display precision.
  var millisecondsValue: Double {
    self / .milliseconds(1)
  }

  /// Performance logs report milliseconds to two decimal places without a unit suffix.
  var logMilliseconds: String {
    String(format: "%.2f", millisecondsValue)
  }
}
