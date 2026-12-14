import Foundation

/// Deleted HealthKit objects only provide an ID. Retain their local end day, never the stages.
public struct SleepHistoryCursor: Sendable, Equatable {
  public let query: HealthMeasurementCursor
  public let timeZone: TimeZone
  public let sampleDays: [UUID: Date]

  public init(query: HealthMeasurementCursor, timeZone: TimeZone, sampleDays: [UUID: Date]) {
    self.query = query
    self.timeZone = timeZone
    self.sampleDays = sampleDays
  }
}

public struct SleepHistoryChanges: Sendable {
  public struct Batch: Sendable {
    public let wakeDays: ClosedRange<Date>
    public let summaries: [SleepSummary]

    public init(wakeDays: ClosedRange<Date>, summaries: [SleepSummary]) {
      self.wakeDays = wakeDays
      self.summaries = summaries
    }
  }

  public let batches: [Batch]
  public let cursor: SleepHistoryCursor?

  public init(batches: [Batch], cursor: SleepHistoryCursor?) {
    self.batches = batches
    self.cursor = cursor
  }
}
