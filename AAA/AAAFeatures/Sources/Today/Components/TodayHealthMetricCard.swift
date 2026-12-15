import AACUseCases
import AAGComponents
import AANModels
import AAODesignSystem
import SwiftUI

struct TodayHealthMetricCard: View {
  let metrics: [TodayHealthMetric]
  let model: TodayViewModel
  let today: DateInterval?

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      ForEach(metrics, id: \.self) { metric in
        if metric != metrics.first {
          Divider()
            .padding(.horizontal, AppPadding.regular)
        }
        let measurement = model.measurement(for: metric)
        NavigationLink(value: TodayDestination.metric(metric)) {
          TodayHealthMetricRow(metric: metric, measurement: measurement, today: today)
            .padding([.horizontal, .top], AppPadding.regular)
            .padding(.bottom, measurement.isBuildingBaseline ? 0 : AppPadding.regular)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        // Keep the info action separate from the row's navigation and combined VoiceOver label.
        if measurement.isBuildingBaseline {
          BaselineInfoButton(metric: metric)
            .padding(.horizontal, AppPadding.regular)
            .padding(.bottom, AppPadding.tiny)
        }
      }
    }
    .fontDesign(.rounded)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(AppColors.groupedSurface, in: .rect(cornerRadius: 16))
  }
}

private extension TodayViewModel.MeasurementState {
  var isBuildingBaseline: Bool {
    if case .baselineSample(_, _, _, .building) = self {
      return true
    }
    return false
  }
}

private struct TodayHealthMetricRow: View {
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
      case let .baselineSample(value, _, referenceMedian, status):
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
        if let referenceMedian {
          HStack(alignment: .firstTextBaseline, spacing: AppSpacing.small) {
            Text(.todayBaselineReferenceMedian)
            TodayMetricValue(metric: metric, value: referenceMedian, style: .statistic)
          }
          .font(.footnote)
          .foregroundStyle(AppColors.secondaryText)
        }
        TodayBaselineStatusView(metric: metric, status: status)
      }
    }
    .tint(metric.tintColor)
  }
}

private struct TodayBaselineStatusView: View {
  @Environment(\.locale) private var locale

  let metric: TodayHealthMetric
  let status: TodayBaselineAssessment.Status

  var body: some View {
    switch status {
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
      Text(label(for: position))
        .font(.footnote.weight(.medium))
        .foregroundStyle(AppColors.primaryText)
    }
  }

  private func label(for position: TodayBaselineAssessment.Position) -> LocalizedStringResource {
    switch position {
    case .belowRange: .todayBaselineBelowRange
    case .withinRange: .todayBaselineWithinRange
    case .aboveRange: .todayBaselineAboveRange
    }
  }
}
