import Foundation
import SwiftData

enum SleepSummaryQuery {
  typealias Record = HealthDataSchemaV1.Record

  static func day(_ day: String) -> FetchDescriptor<Record> {
    var descriptor = FetchDescriptor<Record>(predicate: #Predicate { $0.wakeDay == day })
    descriptor.fetchLimit = 1
    return descriptor
  }

  static func days(from first: String, through last: String) -> FetchDescriptor<Record> {
    FetchDescriptor(predicate: #Predicate { $0.wakeDay >= first && $0.wakeDay <= last })
  }
}
