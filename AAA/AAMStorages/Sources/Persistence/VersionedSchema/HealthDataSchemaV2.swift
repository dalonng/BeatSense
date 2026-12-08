import AANModels
import Foundation
import SwiftData

enum HealthDataSchemaV2: VersionedSchema {
  static let versionIdentifier = Schema.Version(2, 0, 0)
  static let models: [any PersistentModel.Type] = [HealthDataSchemaV1.Record.self, CardiacMeasurement.self]

  @Model final class CardiacMeasurement {
    #Unique<CardiacMeasurement>([\.metricRawValue, \.healthKitUUID, \.ordinal])
    #Index<CardiacMeasurement>([\.metricRawValue, \.endDate])

    var metricRawValue: String
    var healthKitUUID: UUID
    var ordinal: Int
    var startDate: Date
    var endDate: Date
    var value: Double
    var sourceIdentifier: String
    var deviceIdentifier: String?

    init(_ measurement: HealthMeasurement) {
      metricRawValue = measurement.metric.rawValue
      healthKitUUID = measurement.healthKitUUID
      ordinal = measurement.ordinal
      startDate = measurement.startDate
      endDate = measurement.endDate
      value = measurement.value
      sourceIdentifier = measurement.sourceIdentifier
      deviceIdentifier = measurement.deviceIdentifier
    }

    func measurement(for metric: TodayHealthMetric) -> HealthMeasurement {
      HealthMeasurement(
        metric: metric,
        healthKitUUID: healthKitUUID,
        ordinal: ordinal,
        startDate: startDate,
        endDate: endDate,
        value: value,
        sourceIdentifier: sourceIdentifier,
        deviceIdentifier: deviceIdentifier
      )
    }
  }
}
