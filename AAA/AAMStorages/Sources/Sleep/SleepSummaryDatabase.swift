import AANModels
import Foundation
import SwiftData

@ModelActor
actor SleepSummaryDatabase {
  private typealias Record = SleepSummarySchemaV1.Record

  func save(_ summary: SleepSummary, for wakeDay: String) throws {
    try commit {
      // SwiftData upserts on the unique wake day as part of this save.
      modelContext.insert(Record(wakeDay: wakeDay, summary: summary))
    }
  }

  func replaceSummaries(_ summaries: [String: SleepSummary], from first: String, through last: String) throws {
    try commit {
      let rows = try modelContext.fetch(FetchDescriptor<Record>(predicate: #Predicate {
        $0.wakeDay >= first && $0.wakeDay <= last
      }))
      for row in rows where summaries[row.wakeDay] == nil {
        modelContext.delete(row)
      }
      for (day, summary) in summaries {
        modelContext.insert(Record(wakeDay: day, summary: summary))
      }
      try Task.checkCancellation()
    }
  }

  func summary(for wakeDay: String) throws -> SleepSummary? {
    var descriptor = FetchDescriptor<Record>(predicate: #Predicate { $0.wakeDay == wakeDay })
    descriptor.fetchLimit = 1
    return try modelContext.fetch(descriptor).first?.summary
  }

  private func commit(_ changes: () throws -> Void) throws {
    do {
      try changes()
      try modelContext.save()
    } catch {
      modelContext.rollback()
      throw error
    }
  }
}
