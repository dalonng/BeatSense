public extension Duration {
  /// Keep fractional milliseconds so callers can choose their own display precision.
  var millisecondsValue: Double {
    self / .milliseconds(1)
  }
}
