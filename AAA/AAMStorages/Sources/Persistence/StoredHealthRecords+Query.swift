import AANModels
import Foundation
import SwiftData

extension StoredHealthRecords {
  /// Fetch only the two boundary dates, even when years of archived measurements are present.
  static func read<Row: PersistentModel>(
    _ descriptor: FetchDescriptor<Row>, endDate: KeyPath<Row, Date> & Sendable,
    hasRecentAnchor: Bool, hasOlderAnchor: Bool, in context: ModelContext
  ) throws -> Self {
    try Task.checkCancellation()
    let count = try context.fetchCount(descriptor)
    func boundary(_ order: SortOrder) throws -> Date? {
      var query = descriptor
      query.fetchLimit = 1
      query.sortBy = [SortDescriptor(endDate, order: order)]
      query.propertiesToFetch = [endDate]
      return try context.fetch(query).first?[keyPath: endDate]
    }
    let earliest = try count > 0 ? boundary(.forward) : nil
    let latest = try count > 1 ? boundary(.reverse) : earliest
    return Self(
      count: count, earliest: earliest, latest: latest,
      hasRecentAnchor: hasRecentAnchor, hasOlderAnchor: hasOlderAnchor
    )
  }
}
