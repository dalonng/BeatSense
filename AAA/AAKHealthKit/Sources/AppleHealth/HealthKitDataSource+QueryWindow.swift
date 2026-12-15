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
    let earliest = try await store.earliestAuthorizedSampleDate(for: [type])[type]
    try Task.checkCancellation()
    return QueryWindow(in: requested, earliestAuthorized: earliest)
  }
}
