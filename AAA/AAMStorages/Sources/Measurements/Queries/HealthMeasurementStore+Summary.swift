import AANModels
import Foundation
import SwiftData

public extension HealthMeasurementStore {
  /// Read all metrics on the database actor so a page commit cannot split the counts and their projections.
  func storageSummaries() async throws -> [MeasurementStorageSummary] {
    try Task.checkCancellation()
    return try await storage.open().read { context in
      try TodayHealthMetric.allCases.map { metric in
        try Task.checkCancellation()
        let kind = metric.rawValue
        let readings =
          FetchDescriptor<MeasurementQuery.Measurement>(predicate: #Predicate { $0.metricRawValue == kind })
        let days = FetchDescriptor<HealthDataSchemaV4.DailyValue>(predicate: #Predicate { $0.metricRawValue == kind })
        let pages = FetchDescriptor<HealthDataSchemaV6.MeasurementPage>(predicate: #Predicate { $0.metric == kind })
        let records = try StoredHealthRecords.read(
          readings, endDate: \.endDate,
          hasRecentAnchor: MeasurementCursorPersistence.cursor(for: metric, in: context) != nil,
          hasOlderAnchor: MeasurementCursorPersistence.cursor(for: metric, scope: .older, in: context) != nil,
          in: context
        )
        return try MeasurementStorageSummary(
          metric: metric, records: records, dailyValueCount: context.fetchCount(days),
          stagedPageCount: context.fetchCount(pages),
          baselineValidDays: BaselinePersistence.baseline(for: metric, in: context)?.validDays
        )
      }
    }
  }
}
