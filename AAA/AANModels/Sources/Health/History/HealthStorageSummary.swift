import Foundation

/// Metadata for committed records, including history outside the recent sync window.
public struct StoredHealthRecords: Sendable {
  public let count: Int
  public let earliest: Date?
  public let latest: Date?
  public let hasRecentAnchor: Bool
  public let hasOlderAnchor: Bool

  public init(count: Int, earliest: Date?, latest: Date?, hasRecentAnchor: Bool, hasOlderAnchor: Bool) {
    self.count = count
    self.earliest = earliest
    self.latest = latest
    self.hasRecentAnchor = hasRecentAnchor
    self.hasOlderAnchor = hasOlderAnchor
  }
}

public struct MeasurementStorageSummary: Sendable {
  public let metric: TodayHealthMetric
  public let records: StoredHealthRecords
  public let dailyValueCount: Int
  public let stagedPageCount: Int
  /// Absent when no baseline is persisted. A trend day need not be a comparable baseline day.
  public let baselineValidDays: Int?

  public init(
    metric: TodayHealthMetric, records: StoredHealthRecords, dailyValueCount: Int,
    stagedPageCount: Int, baselineValidDays: Int?
  ) {
    self.metric = metric
    self.records = records
    self.dailyValueCount = dailyValueCount
    self.stagedPageCount = stagedPageCount
    self.baselineValidDays = baselineValidDays
  }
}

public struct SleepStorageSummary: Sendable {
  public let records: StoredHealthRecords
  public let hasStages: Bool

  public init(records: StoredHealthRecords, hasStages: Bool) {
    self.records = records
    self.hasStages = hasStages
  }
}
