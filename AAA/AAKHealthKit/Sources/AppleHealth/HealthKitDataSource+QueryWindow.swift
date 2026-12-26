import Foundation
import HealthKit

extension HealthKitDataSource {
  struct QueryWindow {
    let visible: DateInterval
    /// A rolling window may start after the anchored predicate even when access has not changed.
    let earliestAuthorized: Date?

    init?(in requested: DateInterval, earliestAuthorized: Date?) {
      let start = max(requested.start, earliestAuthorized ?? requested.start)
      guard start < requested.end else {
        return nil
      }
      visible = DateInterval(start: start, end: requested.end)
      self.earliestAuthorized = earliestAuthorized
    }
  }

  func queryWindow(
    for type: HKSampleType,
    in requested: DateInterval,
    store: HKHealthStore
  ) async throws -> QueryWindow? {
    HealthKitRequest.record(.authorizedBoundary, target: .init(type))
    let earliest = try await store.earliestAuthorizedSampleDate(for: [type])[type]
    try Task.checkCancellation()
    return QueryWindow(in: requested, earliestAuthorized: earliest)
  }

  /// Reconcile entire local days, merging adjacent dates without crossing gaps or visibility limits.
  static func dailyIntervals(
    for days: Set<Date>,
    in visible: DateInterval,
    calendar: Calendar
  ) throws -> [DateInterval] {
    var intervals: [DateInterval] = []
    for day in days.sorted() {
      guard let fullDay = calendar.dateInterval(of: .day, for: day),
            let range = fullDay.intersection(with: visible), range.duration > 0
      else {
        throw AppleHealthError.queryFailed
      }
      if let last = intervals.last, last.end == range.start {
        intervals[intervals.count - 1] = DateInterval(start: last.start, end: range.end)
      } else {
        intervals.append(range)
      }
    }
    return intervals
  }
}
