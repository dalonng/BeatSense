import Foundation
import SwiftData

enum SleepSummaryQuery {
  typealias Record = HealthDataSchemaV1.Record

  static func previewWindow(
    in interval: DateInterval, calendar: Calendar, context: ModelContext
  ) throws -> ClosedRange<Date>? {
    let key = HistorySyncScope.recent.key(for: "sleep")
    var query = FetchDescriptor<HealthDataSchemaV6.SleepCursor>(predicate: #Predicate { $0.key == key })
    // The sample-to-day index is only needed when reconciling deletions.
    query.propertiesToFetch = [\.anchor, \.predicateStart, \.windowStart, \.windowEnd, \.timeZoneIdentifier]
    guard let cursor = try context.fetch(query).first, !cursor.anchor.isEmpty,
          cursor.timeZoneIdentifier == calendar.timeZone.identifier,
          cursor.windowStart.timeIntervalSinceReferenceDate.isFinite,
          cursor.predicateStart.timeIntervalSinceReferenceDate.isFinite,
          cursor.windowStart < cursor.windowEnd, cursor.predicateStart < cursor.windowEnd,
          cursor.windowEnd <= interval.end,
          let firstWakeDay = calendar.dateInterval(of: .day, for: cursor.windowStart)?.end
    else {
      return nil
    }
    // The sleep query includes one preceding local day for the first overnight session.
    let first = max(interval.start, firstWakeDay, cursor.predicateStart)
    guard first <= cursor.windowEnd else {
      return nil
    }
    return first ... cursor.windowEnd
  }

  static func day(_ day: String) -> FetchDescriptor<Record> {
    var descriptor = FetchDescriptor<Record>(predicate: #Predicate { $0.wakeDay == day })
    descriptor.fetchLimit = 1
    return descriptor
  }

  static func days(from first: String, through last: String) -> FetchDescriptor<Record> {
    FetchDescriptor(predicate: #Predicate { $0.wakeDay >= first && $0.wakeDay <= last })
  }
}
