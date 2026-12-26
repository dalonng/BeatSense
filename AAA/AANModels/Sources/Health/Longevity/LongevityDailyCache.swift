import Foundation

public enum LongevityDailyMetric: Sendable, Hashable {
  case heartPoints
  case restingHeartRate
  case vo2Max
}

/// Daily values and the query cursor that produced them. A missing day differs from zero Heart Points.
public struct LongevityDailyCache: Sendable, Equatable {
  public let daily: [Date: Double]
  public let cursor: HealthMeasurementCursor
  public let calendarIdentifier: String
  public let timeZoneIdentifier: String

  public init(
    daily: [Date: Double], cursor: HealthMeasurementCursor, calendarIdentifier: String, timeZoneIdentifier: String
  ) {
    self.daily = daily
    self.cursor = cursor
    self.calendarIdentifier = calendarIdentifier
    self.timeZoneIdentifier = timeZoneIdentifier
  }
}
