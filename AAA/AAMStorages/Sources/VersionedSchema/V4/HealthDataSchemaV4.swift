import AANModels
import Foundation
import SwiftData

enum HealthDataSchemaV4: VersionedSchema {
  static let versionIdentifier = Schema.Version(4, 0, 0)
  static let models: [any PersistentModel.Type] = HealthDataSchemaV3.models + [
    MeasurementCursor.self, DailyValue.self,
  ]

  @Model final class MeasurementCursor {
    @Attribute(.unique) var metricRawValue: String
    var anchor: Data
    var predicateStart: Date
    var windowStart: Date
    var windowEnd: Date
    var timeZoneIdentifier: String

    init(_ cursor: HealthMeasurementCursor, for metric: TodayHealthMetric, timeZone: TimeZone) {
      metricRawValue = metric.rawValue
      anchor = cursor.anchor
      predicateStart = cursor.predicateStart
      windowStart = cursor.window.start
      windowEnd = cursor.window.end
      timeZoneIdentifier = timeZone.identifier
    }
  }

  @Model final class DailyValue {
    #Unique<DailyValue>([\.metricRawValue, \.day])

    var metricRawValue: String
    var day: Date
    var value: Double

    init(_ reading: DailyHealthValue, for metric: TodayHealthMetric) {
      metricRawValue = metric.rawValue
      day = reading.day
      value = reading.value
    }
  }
}
