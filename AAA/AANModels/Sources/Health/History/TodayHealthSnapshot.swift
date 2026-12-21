import Foundation

/// A preview of the last reconciled cards. It never grants access to a detail timeline.
public struct TodayHealthSnapshot: Equatable, Sendable {
  public let readings: [TodayHealthMetric: TodayHealthReading]
  public let sleep: SleepSummary?

  public init(readings: [TodayHealthMetric: TodayHealthReading], sleep: SleepSummary?) {
    self.readings = readings
    self.sleep = sleep
  }
}

public enum TodayHealthReading: Equatable, Sendable {
  case empty
  case heartRate(HeartRateSummary)
  case bloodOxygen(BloodOxygenSample)
  case respiratoryRateAverage(DailyHealthValue)
  case restingHeartRate(RestingHeartRateSample?, assessment: TodayBaselineAssessment)
  case heartRateVariability(HeartRateVariabilitySample?, assessment: TodayBaselineAssessment)
  case failed
}

public struct TodayBaselineAssessment: Equatable, Sendable {
  public enum Position: Equatable, Sendable {
    case belowRange
    case withinRange
    case aboveRange
  }

  public enum Status: Equatable, Sendable {
    case building
    case noCurrentReading
    case compared(difference: Double, position: Position)
  }

  public let todayValue: Double?
  public let baselineMedian: Double?
  public let status: Status
  public let window: PersonalHealthBaseline.Window?

  public init(
    todayValue: Double?,
    status: Status,
    window: PersonalHealthBaseline.Window?,
    baselineMedian: Double? = nil
  ) {
    self.todayValue = todayValue
    self.baselineMedian = baselineMedian
    self.status = status
    self.window = window
  }
}
