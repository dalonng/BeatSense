import AANModels
import Foundation
import HealthKit

struct MeasurementAnchor {
  let start: Date
  let value: HKQueryAnchor

  /// Older imports mixed local device IDs and product types in one field. Restart only the
  /// recent inputs for personal baselines once, including unfinished pages. Other cursors stay valid.
  private static func archiveKey(for recentMetric: TodayHealthMetric?) -> String {
    switch recentMetric {
    case .heartRate, .restingHeartRate, .heartRateVariability: "baseline.productType.v1"
    default: NSKeyedArchiveRootObjectKey
    }
  }

  /// A rolling history window can move forward without changing the original predicate.
  /// Rebuild if the new window needs older entries, the clock moved back, or access narrowed.
  static func resume(
    _ cursor: HealthMeasurementCursor?, in window: DateInterval, earliest: Date?, recentMetric: TodayHealthMetric? = nil
  ) -> MeasurementAnchor? {
    guard let cursor, cursor.window.start <= window.start, cursor.window.end <= window.end,
          cursor.predicateStart <= max(window.start, earliest ?? window.start),
          earliest.map({ $0 <= cursor.predicateStart }) ?? true
    else {
      return nil
    }
    do {
      let key = archiveKey(for: recentMetric)
      let decoder = try NSKeyedUnarchiver(forReadingFrom: cursor.anchor)
      defer { decoder.finishDecoding() }
      guard decoder.containsValue(forKey: key),
            let anchor = decoder.decodeObject(of: HKQueryAnchor.self, forKey: key), decoder.error == nil
      else {
        return nil
      }
      return MeasurementAnchor(start: cursor.predicateStart, value: anchor)
    } catch {
      // An unreadable cursor is recoverable by replaying just the current window.
      return nil
    }
  }

  func cursor(in window: DateInterval, recentMetric: TodayHealthMetric? = nil) throws -> HealthMeasurementCursor {
    let encoder = NSKeyedArchiver(requiringSecureCoding: true)
    encoder.encode(value, forKey: Self.archiveKey(for: recentMetric))
    encoder.finishEncoding()
    if let error = encoder.error {
      throw error
    }
    return HealthMeasurementCursor(anchor: encoder.encodedData, predicateStart: start, window: window)
  }
}
