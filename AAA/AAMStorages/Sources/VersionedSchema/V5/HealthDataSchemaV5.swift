import Foundation
import SwiftData

enum HealthDataSchemaV5: VersionedSchema {
  static let versionIdentifier = Schema.Version(5, 0, 0)
  static let models: [any PersistentModel.Type] = HealthDataSchemaV4.models + [TodaySnapshot.self]

  @Model final class TodaySnapshot {
    @Attribute(.unique) var key: String
    var asOf: Date
    var timeZoneIdentifier: String
    var readings: Data
    var includeSleep: Bool

    init(asOf: Date, timeZone: TimeZone, readings: Data, includeSleep: Bool) {
      key = "today"
      self.asOf = asOf
      timeZoneIdentifier = timeZone.identifier
      self.readings = readings
      self.includeSleep = includeSleep
    }
  }
}
