import AAGComponents
import AANModels
import AAODesignSystem
import SwiftUI

struct TodayHealthMetricRow: View {
  @Environment(\.locale) private var locale

  let metric: HealthCardMetric
  let measurement: TodayViewModel.MeasurementState
  let today: DateInterval?

  var body: some View {
    TodayMetricRow(
      title: metric == .measurement(.respiratoryRate) ? .todayHealthRespiratoryRateAverage : metric.localizedTitle,
      systemImage: metric.titleSystemImage,
      detail: headerDetail
    ) {
      switch measurement {
      case .loading:
        ProgressView()
          .accessibilityLabel(Text(.todayHealthLoading))
      case .needsSleepConnection:
        Text(.todaySleepConnectionRequired)
          .foregroundStyle(AppColors.secondaryText)
      case .empty:
        Text(metric == .measurement(.respiratoryRate) ? .todayHealthEmptyToday : .todayHealthEmpty)
          .foregroundStyle(AppColors.secondaryText)
      case .failed:
        Text(.todayHealthMetricFailed)
          .foregroundStyle(AppColors.secondaryText)
      case let .heartRate(summary):
        TodayHeartRateSummary(summary: summary)
      case let .sample(value, _):
        TodayMetricValue(metric: metric.valueMetric, value: value, style: .prominent)
      case let .respiratoryRateAverage(average):
        if average.day == today?.start {
          TodayMetricValue(metric: metric.valueMetric, value: average.value, style: .prominent)
        } else {
          // The previous day's verified cards may still be mounted while a date change refreshes.
          ProgressView(.todayHealthLoading)
        }
      case let .baselineSample(latest, _, assessment):
        if metric.usesSleepMedian, assessment.todayValue != nil || latest != nil {
          Text(assessment.todayValue == nil ? .todayHealthLatestReading : .todayBaselineSleepMedian)
            .font(.caption)
            .foregroundStyle(AppColors.secondaryText)
            .fixedSize(horizontal: false, vertical: true)
        }
        if assessment.todayValue == nil, metric != .sleepHeartRate {
          if let latest {
            TodayMetricValue(metric: metric.valueMetric, value: latest, style: .prominent)
          } else {
            Text(.todayHealthEmpty)
              .foregroundStyle(AppColors.secondaryText)
          }
        }
        TodayBaselineStatusView(metric: metric, assessment: assessment)
      }
    }
    .tint(metric.tintColor)
  }

  @ViewBuilder
  private var headerDetail: some View {
    if metric == .measurement(.heartRateVariability), case let .baselineSample(latest?, _, assessment) = measurement,
       assessment.todayValue != nil
    {
      TodayMetricValue(metric: metric.valueMetric, value: latest, style: .statistic)
        .accessibilityLabel(Text(.todayHealthLatestReading))
        .accessibilityValue(TodayMetricValue.label(
          metric: metric.valueMetric,
          value: latest,
          locale: locale,
          spoken: true
        ))
    }
    if let date = measurement.timestamp {
      TodayMetricTimestamp(date, today: today)
        .fixedSize(horizontal: false, vertical: true)
    }
  }
}
