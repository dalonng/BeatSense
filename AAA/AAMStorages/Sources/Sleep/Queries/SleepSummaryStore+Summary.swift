import AANModels
import Foundation
import SwiftData

public extension SleepSummaryStore {
  func storageSummary() async throws -> SleepStorageSummary {
    try Task.checkCancellation()
    return try await storage.open().read { context in
      // A presence check avoids decoding the potentially large sample-to-day index and stage payload.
      func hasAnchor(_ scope: HistorySyncScope) throws -> Bool {
        let key = scope.key(for: "sleep")
        return try context.fetchCount(FetchDescriptor<HealthDataSchemaV6.SleepCursor>(
          predicate: #Predicate { $0.key == key }
        )) > 0
      }
      let records = try StoredHealthRecords.read(
        FetchDescriptor<SleepSummaryQuery.Record>(), endDate: \.endDate,
        hasRecentAnchor: hasAnchor(.recent), hasOlderAnchor: hasAnchor(.older), in: context
      )
      let hasStages = try context.fetchCount(FetchDescriptor<HealthDataSchemaV7.TodaySleep>()) > 0
      return SleepStorageSummary(records: records, hasStages: hasStages)
    }
  }
}
