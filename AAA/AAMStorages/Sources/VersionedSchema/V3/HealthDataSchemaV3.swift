import AANModels
import Foundation
import SwiftData

enum HealthDataSchemaV3: VersionedSchema {
  static let versionIdentifier = Schema.Version(3, 0, 0)
  /// Keep the V2 entity identity. Its metric key and scalar value already support all five quantities.
  static let models: [any PersistentModel.Type] = HealthDataSchemaV2.models + [Baseline.self]

  @Model final class Baseline {
    @Attribute(.unique) var metricRawValue: String
    var lowerBound: Double
    var median: Double
    var upperBound: Double
    var historyStart: Date
    var historyEnd: Date
    var timeZoneIdentifier: String
    var calculatedAt: Date
    var validDays: Int
    var sourceIdentifier: String
    var deviceIdentifier: String?
    var period: Int?
    var recordingDuration: TimeInterval?

    init(_ baseline: PersonalHealthBaseline, for metric: TodayHealthMetric) {
      metricRawValue = metric.rawValue
      lowerBound = baseline.range.lowerBound
      median = baseline.range.median
      upperBound = baseline.range.upperBound
      historyStart = baseline.history.start
      historyEnd = baseline.history.end
      timeZoneIdentifier = baseline.timeZone.identifier
      calculatedAt = baseline.calculatedAt
      validDays = baseline.validDays
      sourceIdentifier = baseline.sourceIdentifier
      deviceIdentifier = baseline.deviceIdentifier
      // Preserve the V3 column for migration. Only legacy clock-based HRV ranges have a period.
      period = nil
      recordingDuration = baseline.recordingDuration
    }

    var value: PersonalHealthBaseline? {
      guard let range = HealthBaselineRange(lowerBound: lowerBound, median: median, upperBound: upperBound),
            let zone = TimeZone(identifier: timeZoneIdentifier), historyStart < historyEnd
      else {
        return nil
      }
      return PersonalHealthBaseline(
        range: range, history: DateInterval(start: historyStart, end: historyEnd), timeZone: zone,
        calculatedAt: calculatedAt, validDays: validDays, sourceIdentifier: sourceIdentifier,
        deviceIdentifier: deviceIdentifier, recordingDuration: recordingDuration
      )
    }
  }
}
