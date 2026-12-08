import AANModels
import Foundation
import SwiftData

/// Stores one summary per Gregorian wake date in the time zone supplied by the caller.
public actor SleepSummaryStore {
  public enum StoreError: Error, Equatable {
    case invalidSummary
    case invalidWakeDate
  }

  private let directory: URL
  private var database: SleepSummaryDatabase?

  public init() {
    self.init(directory: URL.applicationSupportDirectory.appending(path: "SleepSummaries", directoryHint: .isDirectory))
  }

  init(directory: URL) {
    self.directory = directory
  }

  /// A later save for the same local wake date replaces the entire summary, including its stages.
  public func save(_ summary: SleepSummary, timeZone: TimeZone = .current) async throws {
    try Self.validate(summary)
    let wakeDay = Self.wakeDay(containing: summary.endDate, timeZone: timeZone)
    try await open().save(summary, for: wakeDay)
  }

  public func summary(forWakeDayContaining date: Date, timeZone: TimeZone = .current) async throws -> SleepSummary? {
    guard date.timeIntervalSinceReferenceDate.isFinite else {
      throw StoreError.invalidWakeDate
    }
    let wakeDay = Self.wakeDay(containing: date, timeZone: timeZone)
    return try await open().summary(for: wakeDay)
  }
}

private extension SleepSummaryStore {
  static func wakeDay(containing date: Date, timeZone: TimeZone) -> String {
    date.formatted(Date.ISO8601FormatStyle(timeZone: timeZone).year().month().day())
  }

  static func validate(_ summary: SleepSummary) throws {
    let elapsed = summary.endDate.timeIntervalSince(summary.startDate)
    let stages = summary.stageDurations.values
    guard elapsed.isFinite, elapsed > 0,
          stages.allSatisfy({ $0.isFinite && $0 >= 0 })
    else {
      throw StoreError.invalidSummary
    }
    // Stage intervals are disjoint. Allow rounding from adding their fractional seconds.
    let observed = stages.reduce(0, +)
    guard observed - elapsed <= elapsed.ulp * Double(stages.count) else {
      throw StoreError.invalidSummary
    }
  }

  func open() throws -> SleepSummaryDatabase {
    if let database {
      return database
    }
    let container = try ProtectedModelContainer.make(
      schema: Schema(versionedSchema: SleepSummarySchemaV1.self),
      directory: directory,
      filename: "SleepSummaries.store"
    )
    let database = SleepSummaryDatabase(modelContainer: container)
    self.database = database
    return database
  }
}
