import AANModels
import AAODesignSystem
import SwiftUI

public extension PersonalHealthBaseline.Window {
  var shortBaselineLabel: LocalizedStringResource? {
    self == .fourWeeks ? nil : .todayBaselineShortWindow(rawValue)
  }
}

extension ColorScheme {
  var baselineGreen: Color {
    self == .light ? AppColors.success : AppColors.success.mix(with: AppColors.primaryText, by: 0.3)
  }
}

extension TodayBaselineAssessment.Position {
  var localizedLabel: LocalizedStringResource {
    switch self {
    case .belowRange: .todayBaselineBelowRange
    case .withinRange: .todayBaselineWithinRange
    case .aboveRange: .todayBaselineAboveRange
    }
  }

  func indicator(for metric: TodayHealthMetric, colorScheme: ColorScheme) -> (systemImage: String, color: Color)? {
    // The arrows describe the reading's direction relative to the range, not a change since yesterday.
    switch (metric, self) {
    case (.restingHeartRate, .belowRange):
      ("arrow.down.circle.fill", colorScheme.baselineGreen)
    case (.heartRateVariability, .aboveRange):
      ("arrow.up.circle.fill", colorScheme.baselineGreen)
    case (.restingHeartRate, .aboveRange), (.heartRateVariability, .belowRange):
      ("exclamationmark.circle.fill", AppColors.warning.mix(with: AppColors.primaryText, by: 0.2))
    case (.restingHeartRate, .withinRange), (.heartRateVariability, .withinRange):
      ("checkmark", colorScheme.baselineGreen)
    case (.heartRate, _), (.bloodOxygen, _), (.respiratoryRate, _):
      nil
    }
  }
}
