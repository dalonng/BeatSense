import AAGComponents
import AANModels
import AAODesignSystem
import SwiftUI

struct TodayHealthMetricRow: View {
  let metric: TodayHealthMetric
  let measurement: TodayViewModel.MeasurementState
  let today: DateInterval?

  var body: some View {
    TodayMetricRow(
      title: metric == .respiratoryRate ? .todayHealthRespiratoryRateAverage : metric.localizedTitle,
      systemImage: metric.titleSystemImage,
      timestamp: measurement.timestamp,
      today: today
    ) {
      switch measurement {
      case .loading:
        ProgressView()
          .accessibilityLabel(Text(.todayHealthLoading))
      case .empty:
        Text(metric == .respiratoryRate ? .todayHealthEmptyToday : .todayHealthEmpty)
          .foregroundStyle(AppColors.secondaryText)
      case .failed:
        Text(.todayHealthMetricFailed)
          .foregroundStyle(AppColors.secondaryText)
      case let .heartRate(summary):
        TodayHeartRateSummary(summary: summary)
      case let .sample(value, _):
        TodayMetricValue(metric: metric, value: value, style: .prominent)
      case let .respiratoryRateAverage(average):
        if average.day == today?.start {
          TodayMetricValue(metric: metric, value: average.value, style: .prominent)
        } else {
          // The previous day's verified cards may still be mounted while a date change refreshes.
          ProgressView(.todayHealthLoading)
        }
      case let .baselineSample(value, _, assessment):
        if let value {
          if metric == .heartRateVariability {
            Text(.todayHealthLatestReading)
              .font(.caption)
              .foregroundStyle(AppColors.secondaryText)
          }
          TodayMetricValue(metric: metric, value: value, style: .prominent)
        } else {
          Text(.todayHealthEmpty)
            .foregroundStyle(AppColors.secondaryText)
        }
        if metric == .heartRateVariability, let referenceMedian = assessment.todayValue {
          HStack(alignment: .firstTextBaseline, spacing: AppSpacing.small) {
            Text(.todayBaselineReferenceMedian)
            TodayMetricValue(metric: metric, value: referenceMedian, style: .statistic)
          }
          .font(.footnote)
          .foregroundStyle(AppColors.secondaryText)
        }
        TodayBaselineStatusView(metric: metric, assessment: assessment)
      }
    }
    .tint(metric.tintColor)
  }
}
