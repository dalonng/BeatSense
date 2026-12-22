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
      case .empty:
        Text(emptyLabel)
          .foregroundStyle(AppColors.secondaryText)
      case .failed:
        Text(.todayHealthMetricFailed)
          .foregroundStyle(AppColors.secondaryText)
      case let .heartRate(summary):
        TodayHeartRateSummary(summary: summary)
      case let .sample(value, _):
        TodayReferenceReading(metric: metric.valueMetric, value: value)
      case let .respiratoryRateAverage(average):
        if average.day == today?.start {
          TodayReferenceReading(metric: .respiratoryRate, value: average.value)
        } else {
          // The previous day's verified cards may still be mounted while a date change refreshes.
          ProgressView(.todayHealthLoading)
        }
      case let .baselineSample(latest, date, assessment):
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
        if metric == .measurement(.vo2Max), let date {
          // Infrequent estimates often include both a date and time. Keep the full title on its own line.
          HStack(alignment: .firstTextBaseline, spacing: AppSpacing.small) {
            Text(.todayHealthLatestReading)
            TodayMetricTimestamp(date, today: today)
          }
          .font(.caption)
          .foregroundStyle(AppColors.secondaryText)
          .fixedSize(horizontal: false, vertical: true)
        }
      }
    }
    .tint(metric.tintColor)
  }

  private var emptyLabel: LocalizedStringResource {
    switch metric {
    case .measurement(.respiratoryRate): .todayHealthEmptyToday
    case .measurement(.vo2Max): .todayHealthEmptyCardioFitness
    default: .todayHealthEmpty
    }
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
    if metric != .measurement(.vo2Max), let date = measurement.timestamp {
      TodayMetricTimestamp(date, today: today)
        .fixedSize(horizontal: false, vertical: true)
    }
  }
}
