import AANModels
import Foundation

enum BaselineValidation {
  static func validate(
    _ baseline: PersonalHealthBaseline, for window: MeasurementWindow, measurementCount: Int
  ) throws {
    guard baseline.history.start >= window.interval.start, baseline.history.duration > 0,
          baseline.history.end <= window.interval.end, baseline.calculatedAt == window.interval.end,
          baseline.validDays <= measurementCount,
          let historyWindow = baseline.window, historyWindow.applies(to: window.metric),
          (historyWindow.minimumValidDays ... historyWindow.rawValue).contains(baseline.validDays),
          baseline.isValid(for: window.metric)
    else {
      throw HealthMeasurementStore.StoreError.invalidBaseline
    }
    if window.metric == .vo2Max {
      // The latest measurement day is the comparison, never part of its own reference.
      guard baseline.history.end == baseline.calculatedAt, baseline.validDays < historyWindow.rawValue,
            baseline.validDays < measurementCount
      else {
        throw HealthMeasurementStore.StoreError.invalidBaseline
      }
    }
  }
}

extension PersonalHealthBaseline.Window {
  func applies(to metric: TodayHealthMetric) -> Bool {
    metric == .vo2Max ? self == .ninetyDays : Self.adaptive.contains(self)
  }
}

private extension PersonalHealthBaseline {
  func isValid(for metric: TodayHealthMetric) -> Bool {
    switch metric {
    case .restingHeartRate, .vo2Max:
      return metric.isValidMeasurementValue(range.lowerBound) && recordingDuration == nil
    case .heartRateVariability:
      guard let recordingDuration, recordingDuration.isFinite else {
        return false
      }
      return metric.isValidMeasurementValue(range.lowerBound) && recordingDuration >= 0
    case .heartRate, .bloodOxygen, .respiratoryRate:
      return false
    }
  }
}
