import Foundation
import SwiftData

enum HealthDataSchemaV7: VersionedSchema {
  static let versionIdentifier = Schema.Version(7, 0, 0)
  static let models: [any PersistentModel.Type] = HealthDataSchemaV6.models + [TodaySleep.self]

  /// Detailed intervals belong only to the current wake day. Older records keep their summaries.
  @Model final class TodaySleep {
    @Attribute(.unique) var key: String
    var wakeDay: String
    var timeZoneIdentifier: String
    var stages: Data

    init(wakeDay: String, timeZone: TimeZone, stages: Data) {
      key = "today"
      self.wakeDay = wakeDay
      timeZoneIdentifier = timeZone.identifier
      self.stages = stages
    }
  }
}
