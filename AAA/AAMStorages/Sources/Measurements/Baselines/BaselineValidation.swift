import AANModels
import Foundation

enum BaselineValidation {
  static func validate(
    _ baseline: PersonalHealthBaseline, for window: MeasurementWindow, measurementCount: Int
  ) throws {
    guard baseline.history.start >= window.interval.start, baseline.history.duration > 0,
          baseline.history.end <= window.interval.end, baseline.calculatedAt == window.interval.end,
          baseline.validDays <= measurementCount,
          let historyWindow = baseline.window,
          (historyWindow.minimumValidDays ... historyWindow.rawValue).contains(baseline.validDays),
          baseline.isValid(for: window.metric)
    else {
      throw HealthMeasurementStore.StoreError.invalidBaseline
    }
  }
}

private extension PersonalHealthBaseline {
  func isValid(for metric: TodayHealthMetric) -> Bool {
    switch metric {
    case .restingHeartRate:
      return metric.isValidMeasurementValue(range.lowerBound) && period == nil && recordingDuration == nil
    case .heartRateVariability:
      guard let period, let recordingDuration, recordingDuration.isFinite else {
        return false
      }
      return metric.isValidMeasurementValue(range.lowerBound) && (0 ..< Self.periodCount).contains(period)
        && recordingDuration >= 0
    case .heartRate, .bloodOxygen, .respiratoryRate:
      return false
    }
  }
}
