import AANModels
import Foundation
import SwiftData

@ModelActor
actor SleepSummaryDatabase {
  private typealias Record = SleepSummarySchemaV1.Record

  func save(_ summary: SleepSummary, for wakeDay: String) throws {
    do {
      // SwiftData upserts on the unique wake day as part of this save.
      modelContext.insert(Record(wakeDay: wakeDay, summary: summary))
      try modelContext.save()
    } catch {
      modelContext.rollback()
      throw error
    }
  }

  func summary(for wakeDay: String) throws -> SleepSummary? {
    var descriptor = FetchDescriptor<Record>(predicate: #Predicate { $0.wakeDay == wakeDay })
    descriptor.fetchLimit = 1
    return try modelContext.fetch(descriptor).first?.summary
  }
}
