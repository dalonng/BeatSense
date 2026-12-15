import Foundation

public extension DateInterval {
  /// Adjacent windows share a boundary. Only the later window includes that instant.
  var halfOpenRange: Range<Date> {
    start ..< end
  }
}
