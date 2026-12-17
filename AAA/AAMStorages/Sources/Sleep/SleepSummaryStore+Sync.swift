import AANModels
import Foundation
import SwiftData

public extension SleepSummaryStore {
  func cursor(scope: HistorySyncScope = .recent) async throws -> SleepHistoryCursor? {
    try Task.checkCancellation()
    let key = scope.key(for: "sleep")
    return try await storage.open().read { context in
      let descriptor = FetchDescriptor<HealthDataSchemaV6.SleepCursor>(predicate: #Predicate { $0.key == key })
      guard let row = try context.fetch(descriptor).first,
            row.windowStart < row.windowEnd, !row.anchor.isEmpty,
            let zone = TimeZone(identifier: row.timeZoneIdentifier)
      else {
        return nil
      }
      let query = HealthMeasurementCursor(
        anchor: row.anchor, predicateStart: row.predicateStart,
        window: DateInterval(start: row.windowStart, end: row.windowEnd)
      )
      let index = try PropertyListDecoder().decode([UUID: Date].self, from: row.sampleDays)
      return SleepHistoryCursor(query: query, timeZone: zone, sampleDays: index)
    }
  }

  func apply(
    _ changes: SleepHistoryChanges, timeZone: TimeZone, scope: HistorySyncScope = .recent, today: Date = .now
  ) async throws {
    let key = scope.key(for: "sleep")
    if scope == .older {
      guard let cursor = changes.cursor,
            changes.batches.allSatisfy({ $0.todaySession == nil && $0.wakeDays.upperBound < cursor.query.window.end })
      else {
        throw StoreError.invalidWakeDate
      }
    }
    try Task.checkCancellation()
    let batches = try changes.batches.map {
      try SleepSummaryBatch(
        $0.summaries,
        from: $0.wakeDays.lowerBound,
        through: $0.wakeDays.upperBound,
        timeZone: timeZone,
        todaySession: $0.todaySession
      )
    }
    try await storage.open().commit { context in
      for batch in batches {
        try batch.apply(to: context)
      }
      if scope == .recent {
        try TodaySleepPersistence.reconcile(batches, today: today, timeZone: timeZone, in: context)
      }
      if let cursor = changes.cursor {
        guard cursor.timeZone == timeZone, !cursor.query.anchor.isEmpty,
              cursor.query.window.duration > 0, cursor.query.predicateStart < cursor.query.window.end
        else {
          throw StoreError.invalidWakeDate
        }
        let index = try PropertyListEncoder().encode(cursor.sampleDays)
        let row = HealthDataSchemaV6.SleepCursor(cursor: cursor.query, timeZone: timeZone, sampleDays: index)
        row.key = key
        context.insert(row)
      } else {
        let descriptor = FetchDescriptor<HealthDataSchemaV6.SleepCursor>(predicate: #Predicate { $0.key == key })
        for row in try context.fetch(descriptor) {
          context.delete(row)
        }
      }
      try Task.checkCancellation()
    }
  }
}
