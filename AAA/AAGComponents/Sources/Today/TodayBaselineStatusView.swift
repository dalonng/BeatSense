import AANModels
import AAODesignSystem
import SwiftUI

public struct TodayBaselineStatusView: View {
  @Environment(\.locale) private var locale

  private let metric: TodayHealthMetric
  private let assessment: TodayBaselineAssessment

  public init(metric: TodayHealthMetric, assessment: TodayBaselineAssessment) {
    self.metric = metric
    self.assessment = assessment
  }

  public var body: some View {
    if let label = assessment.window?.shortBaselineLabel {
      Text(label)
        .font(.caption)
        .foregroundStyle(AppColors.secondaryText)
    }
    switch assessment.status {
    case .building:
      EmptyView()
    case .noCurrentReading:
      Text(metric == .heartRateVariability ? .todayBaselineNoComparableReading : .todayBaselineNoCurrentReading)
        .font(.footnote.weight(.medium))
        .foregroundStyle(AppColors.secondaryText)
    case let .compared(difference, position):
      let number = (abs(difference) <= 0.05 ? 0 : difference).formatted(
        .number.precision(.fractionLength(0 ... 1)).sign(strategy: .always(includingZero: false)).locale(locale)
      )
      Text(
        metric == .restingHeartRate ?
          .todayBaselineHeartRateDifference(number) : .todayBaselineHeartRateVariabilityDifference(number)
      )
      .font(.footnote.monospacedDigit())
      .foregroundStyle(AppColors.secondaryText)
      Text(position.localizedLabel)
        .font(.footnote.weight(.medium))
        .foregroundStyle(AppColors.primaryText)
    }
  }
}
