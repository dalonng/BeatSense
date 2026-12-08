import AANModels
import Foundation
import SwiftData

enum SleepSummarySchemaV1: VersionedSchema {
  static let versionIdentifier = Schema.Version(1, 0, 0)
  static let models: [any PersistentModel.Type] = [Record.self]

  @Model final class Record {
    @Attribute(.unique) var wakeDay: String
    var startDate: Date
    var endDate: Date
    var awake: TimeInterval?
    var asleep: TimeInterval?
    var rem: TimeInterval?
    var core: TimeInterval?
    var deep: TimeInterval?

    init(wakeDay: String, summary: SleepSummary) {
      self.wakeDay = wakeDay
      startDate = summary.startDate
      endDate = summary.endDate
      awake = summary.stageDurations[.awake]
      asleep = summary.stageDurations[.asleep]
      rem = summary.stageDurations[.rem]
      core = summary.stageDurations[.core]
      deep = summary.stageDurations[.deep]
    }

    var summary: SleepSummary {
      var durations: [SleepSample.State: TimeInterval] = [:]
      durations[.awake] = awake
      durations[.asleep] = asleep
      durations[.rem] = rem
      durations[.core] = core
      durations[.deep] = deep
      return SleepSummary(startDate: startDate, endDate: endDate, stageDurations: durations)
    }
  }
}
