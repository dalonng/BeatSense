import AANModels
import Foundation
import HealthKit

struct MeasurementAnchor {
  let start: Date
  let value: HKQueryAnchor

  /// A rolling 30-day display window can move forward without changing the original predicate.
  /// Rebuild if the new window needs older entries, the clock moved back, or access narrowed.
  static func resume(
    _ cursor: HealthMeasurementCursor?, in window: DateInterval, earliest: Date?
  ) -> MeasurementAnchor? {
    guard let cursor, cursor.window.start <= window.start, cursor.window.end <= window.end,
          cursor.predicateStart <= max(window.start, earliest ?? window.start),
          earliest.map({ $0 <= cursor.predicateStart }) ?? true
    else {
      return nil
    }
    do {
      guard let anchor = try NSKeyedUnarchiver.unarchivedObject(ofClass: HKQueryAnchor.self, from: cursor.anchor) else {
        return nil
      }
      return MeasurementAnchor(start: cursor.predicateStart, value: anchor)
    } catch {
      // An unreadable cursor is recoverable by replaying just the current window.
      return nil
    }
  }

  func cursor(in window: DateInterval) throws -> HealthMeasurementCursor {
    let data = try NSKeyedArchiver.archivedData(withRootObject: value, requiringSecureCoding: true)
    return HealthMeasurementCursor(anchor: data, predicateStart: start, window: window)
  }
}
