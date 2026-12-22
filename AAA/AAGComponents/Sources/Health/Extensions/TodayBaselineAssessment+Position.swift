import AANModels
import AAODesignSystem
import SwiftUI

public extension PersonalHealthBaseline.Window {
  var shortBaselineLabel: LocalizedStringResource? {
    switch self {
    case .oneWeek, .twoWeeks: .todayBaselineShortWindow(rawValue)
    case .fourWeeks, .ninetyDays: nil
    }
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

  func indicator(for metric: HealthCardMetric, colorScheme: ColorScheme) -> (systemImage: String, color: Color)? {
    // The arrows describe the reading's direction relative to the range, not a change since yesterday.
    switch (metric, self) {
    case (.measurement(.restingHeartRate), .belowRange), (.sleepHeartRate, .belowRange):
      ("arrow.down.circle.fill", colorScheme.baselineGreen)
    case (.measurement(.heartRateVariability), .aboveRange), (.measurement(.vo2Max), .aboveRange):
      ("arrow.up.circle.fill", colorScheme.baselineGreen)
    case (.measurement(.restingHeartRate), .aboveRange), (.sleepHeartRate, .aboveRange),
         (.measurement(.heartRateVariability), .belowRange), (.measurement(.vo2Max), .belowRange):
      ("exclamationmark.circle.fill", AppColors.warning.mix(with: AppColors.primaryText, by: 0.2))
    case (.measurement(.restingHeartRate), .withinRange), (.sleepHeartRate, .withinRange),
         (.measurement(.heartRateVariability), .withinRange), (.measurement(.vo2Max), .withinRange):
      ("checkmark", colorScheme.baselineGreen)
    case (.measurement(.heartRate), _), (.measurement(.bloodOxygen), _), (.measurement(.respiratoryRate), _):
      nil
    }
  }
}
