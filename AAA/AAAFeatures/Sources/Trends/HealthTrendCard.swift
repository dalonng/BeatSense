import AACUseCases
import AAGComponents
import AANModels
import AAODesignSystem
import AARFoundation
import SwiftUI

struct HealthTrendCard: View {
  enum Content {
    case measurement(TodayHealthMetric, series: RefreshHealthTrends.Series, baseline: RefreshHealthTrends.Baseline?)
    case sleepHeartRate(SleepHeartRate)

    var metric: HealthCardMetric {
      switch self {
      case let .measurement(metric, _, _): .measurement(metric)
      case .sleepHeartRate: .sleepHeartRate
      }
    }
  }

  let content: Content
  let interval: DateInterval
  let calendar: Calendar
  var isLoading = false
  var retryRead: (@MainActor () -> Void)?

  var body: some View {
    VStack(alignment: .leading, spacing: AppSpacing.small) {
      VStack(alignment: .leading, spacing: AppSpacing.tiny) {
        Label {
          Text(content.metric.localizedTitle)
            .foregroundStyle(.tint)
        } icon: {
          Image(systemName: content.metric.titleSystemImage)
            .foregroundStyle(.tint)
            .accessibilityHidden(true)
        }
        .font(.headline)
        .accessibilityAddTraits(.isHeader)

        Text(aggregation)
          .font(.subheadline)
          .foregroundStyle(AppColors.secondaryText)
      }

      switch content {
      case let .measurement(_, .readings(readings), baseline), let .sleepHeartRate(.ready(_, readings, baseline)):
        chart(readings: readings, baseline: baseline)
      case .sleepHeartRate(.loading):
        ProgressView(.todayHealthLoading)
      case .sleepHeartRate(.needsAuthorization):
        Text(.todaySleepConnectionRequired)
          .foregroundStyle(AppColors.secondaryText)
      case .measurement(_, .failed, _), .sleepHeartRate(.failed):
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
    .tint(content.metric.tintColor)
  }

  @ViewBuilder
  private func chart(readings: [DailyHealthValue], baseline: RefreshHealthTrends.Baseline?) -> some View {
    let metric = content.metric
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
    if baseline == nil, metric.supportsBaseline {
      BaselineInfoButton(metric: metric)
    }
  }

  private var aggregation: LocalizedStringResource {
    switch content.metric {
    case .measurement(.heartRate), .measurement(.respiratoryRate): .trendsDailyAverage
    case .measurement(.heartRateVariability), .sleepHeartRate: .trendsSleepMedian
    case .measurement(.restingHeartRate), .measurement(.bloodOxygen): .trendsDailyLatest
    }
  }
}
