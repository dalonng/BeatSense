import AANModels
import Foundation
import SwiftData

enum HealthDataSchemaV6: VersionedSchema {
  static let versionIdentifier = Schema.Version(6, 0, 0)
  static let models: [any PersistentModel.Type] = HealthDataSchemaV5.models + [MeasurementPage.self, SleepCursor.self]

  /// Temporary pages keep an interrupted import separate from the last complete, visible projection.
  @Model final class MeasurementPage {
    #Index<MeasurementPage>([\.metric, \.position])
    var metric: String
    var position: Int
    var anchor: Data
    var predicateStart: Date
    var windowStart: Date
    var windowEnd: Date
    var payload: Data

    init(metric: TodayHealthMetric, position: Int, cursor: HealthMeasurementCursor, payload: Data) {
      self.metric = metric.rawValue
      self.position = position
      anchor = cursor.anchor
      predicateStart = cursor.predicateStart
      windowStart = cursor.window.start
      windowEnd = cursor.window.end
      self.payload = payload
    }
  }

  @Model final class SleepCursor {
    @Attribute(.unique) var key: String
    var anchor: Data
    var predicateStart: Date
    var windowStart: Date
    var windowEnd: Date
    var timeZoneIdentifier: String
    var sampleDays: Data

    init(cursor: HealthMeasurementCursor, timeZone: TimeZone, sampleDays: Data) {
      key = "sleep"
      anchor = cursor.anchor
      predicateStart = cursor.predicateStart
      windowStart = cursor.window.start
      windowEnd = cursor.window.end
      timeZoneIdentifier = timeZone.identifier
      self.sampleDays = sampleDays
    }
  }
}
