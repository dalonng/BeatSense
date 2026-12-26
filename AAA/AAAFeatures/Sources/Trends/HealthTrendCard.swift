import AACUseCases
import AAGComponents
import AANModels
import AAODesignSystem
import AARFoundation
import SwiftUI

struct HealthTrendCard: View {
  enum Content {
    case sleepDuration(RefreshHealthTrends.Series?)
    case measurement(TodayHealthMetric, series: RefreshHealthTrends.Series?, baseline: RefreshHealthTrends.Baseline?)
    case sleepHeartRate(SleepHeartRate)

    var metric: HealthTrendChart.Metric {
      switch self {
      case .sleepDuration: .sleepDuration
      case let .measurement(metric, _, _): .reading(.measurement(metric))
      case .sleepHeartRate: .reading(.sleepHeartRate)
      }
    }
  }

  let content: Content
  let interval: DateInterval
  let calendar: Calendar
  var defaultSummary = HealthTrendChart.DefaultSummary.periodAverage
  var connectsGaps = false
  var isLoading = false
  var retryRead: (@MainActor () -> Void)?

  var body: some View {
    let metric = content.metric
    VStack(alignment: .leading, spacing: AppSpacing.small) {
      VStack(alignment: .leading, spacing: AppSpacing.tiny) {
        Label(metric.localizedTitle, systemImage: metric.titleSystemImage)
          .foregroundStyle(.tint)
          .font(.headline)
          .accessibilityAddTraits(.isHeader)

        Text(metric.aggregation)
          .font(.subheadline)
          .foregroundStyle(AppColors.secondaryText)
      }

      switch content {
      case let .sleepDuration(.readings(readings)):
        chart(readings: readings, baseline: nil)
      case let .measurement(_, .readings(readings), baseline), let .sleepHeartRate(.ready(_, readings, baseline)):
        chart(readings: readings, baseline: baseline)
      case .sleepDuration(nil), .measurement(_, nil, _), .sleepHeartRate(.loading):
        ProgressView(.todayHealthLoading)
      case .sleepDuration(.failed), .measurement(_, .failed, _), .sleepHeartRate(.failed):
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
        defaultSummary: defaultSummary,
        connectsGaps: connectsGaps,
        baseline: baseline.map {
          .init(
            range: $0.range,
            medianLabel: $0.window.shortBaselineLabel ?? .healthPersonalBaseline,
            usualRangeLabel: .trendsUsualRange
          )
        }
      )
    }
    if baseline == nil, case let .reading(card) = metric, card.supportsBaseline {
      BaselineInfoButton(metric: card)
    }
  }
}

private extension HealthTrendChart.Metric {
  var localizedTitle: LocalizedStringResource {
    switch self {
    case .sleepDuration: .todayHealthSleep
    case let .reading(card): card.localizedTitle
    }
  }

  var titleSystemImage: String {
    switch self {
    case .sleepDuration: "bed.double.fill"
    case let .reading(card): card.titleSystemImage
    }
  }

  var tintColor: Color {
    switch self {
    case .sleepDuration: .teal
    case let .reading(card): card.tintColor
    }
  }

  var aggregation: LocalizedStringResource {
    switch self {
    case .sleepDuration: .trendsSleepDuration
    case .reading(.measurement(.heartRate)), .reading(.measurement(.respiratoryRate)): .trendsDailyAverage
    case .reading(.measurement(.heartRateVariability)), .reading(.sleepHeartRate): .trendsSleepMedian
    case .reading(.measurement(.restingHeartRate)), .reading(.measurement(.bloodOxygen)),
         .reading(.measurement(.vo2Max)): .trendsDailyLatest
    }
  }
}
