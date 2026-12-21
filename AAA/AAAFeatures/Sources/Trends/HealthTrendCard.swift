import AACUseCases
import AAGComponents
import AANModels
import AAODesignSystem
import AARFoundation
import SwiftUI

struct HealthTrendCard: View {
  let metric: TodayHealthMetric
  let series: RefreshHealthTrends.Series
  let baseline: RefreshHealthTrends.Baseline?
  let interval: DateInterval
  let calendar: Calendar
  let isLoading: Bool
  let retryRead: (@MainActor () -> Void)?

  var body: some View {
    VStack(alignment: .leading, spacing: AppSpacing.small) {
      VStack(alignment: .leading, spacing: AppSpacing.tiny) {
        Label {
          Text(metric.localizedTitle)
            .foregroundStyle(.tint)
        } icon: {
          Image(systemName: metric.titleSystemImage)
            .foregroundStyle(.tint)
            .accessibilityHidden(true)
        }
        .font(.headline)
        .accessibilityAddTraits(.isHeader)

        Text(aggregation)
          .font(.subheadline)
          .foregroundStyle(AppColors.secondaryText)
      }

      switch series {
      case let .readings(readings):
        let visibleReadings = readings.filter { interval.halfOpenRange.contains($0.day) }
        if visibleReadings.isEmpty {
          Text(.trendsEmpty)
            .foregroundStyle(AppColors.secondaryText)
        }
        if !visibleReadings.isEmpty || baseline != nil {
          HealthTrendChart(
            metric: metric,
            title: metric.localizedTitle,
            noReadingLabel: .trendsNoReading,
            readings: visibleReadings,
            interval: interval,
            calendar: calendar,
            baseline: baseline.map {
              .init(
                range: $0.range,
                medianLabel: $0.window.shortBaselineLabel ?? .healthPersonalBaseline,
                usualRangeLabel: .trendsUsualRange
              )
            }
          )
        }
        if baseline == nil, metric == .restingHeartRate || metric == .heartRateVariability {
          BaselineInfoButton(metric: metric)
        }
      case .failed:
        if let retryRead {
          HealthRetryView(
            message: Text(.todayHealthMetricFailed).foregroundStyle(AppColors.secondaryText),
            isLoading: isLoading,
            retry: retryRead
          )
        } else {
          Text(.todayHealthReadFailedAutoRetry)
            .foregroundStyle(AppColors.secondaryText)
        }
      }
    }
    .fontDesign(.rounded)
    .healthCardContent()
    .tint(metric.tintColor)
  }

  private var aggregation: LocalizedStringResource {
    switch metric {
    case .heartRate, .respiratoryRate: .trendsDailyAverage
    case .heartRateVariability: .trendsSleepMedian
    case .restingHeartRate, .bloodOxygen: .trendsDailyLatest
    }
  }
}
