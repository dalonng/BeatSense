import Foundation

public extension DateInterval {
  /// Callers decide separately whether a zero-length window is valid.
  var hasFiniteBounds: Bool {
    start.timeIntervalSinceReferenceDate.isFinite && end.timeIntervalSinceReferenceDate.isFinite && duration.isFinite
  }
}
