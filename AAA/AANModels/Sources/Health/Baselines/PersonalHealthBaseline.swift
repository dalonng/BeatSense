import Foundation

/// A range derived from completed local days and the recording conditions used for comparison.
public struct PersonalHealthBaseline: Equatable, Sendable {
  public static let historyDays = 28
  public static let minimumValidDays = 21

  public let range: HealthBaselineRange
  public let history: DateInterval
  public let timeZone: TimeZone
  public let calculatedAt: Date
  public let validDays: Int
  public let sourceIdentifier: String
  public let deviceIdentifier: String?
  /// HRV uses one of twelve two-hour blocks and a matching recording duration.
  public let period: Int?
  public let recordingDuration: TimeInterval?

  public init(
    range: HealthBaselineRange, history: DateInterval, timeZone: TimeZone, calculatedAt: Date,
    validDays: Int, sourceIdentifier: String, deviceIdentifier: String?, period: Int?, recordingDuration: TimeInterval?
  ) {
    self.range = range
    self.history = history
    self.timeZone = timeZone
    self.calculatedAt = calculatedAt
    self.validDays = validDays
    self.sourceIdentifier = sourceIdentifier
    self.deviceIdentifier = deviceIdentifier
    self.period = period
    self.recordingDuration = recordingDuration
  }
}
