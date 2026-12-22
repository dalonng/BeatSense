import AAGComponents
import AAODesignSystem
import SwiftUI

/// The daily median belongs to a wake date. Show the same nightly values as Trends,
/// never an intraday chart of all heart rate samples.
struct TodaySleepHeartRateDetailScreen: View {
  @State private var period = TrendsPeriod.thirtyDays
  let model: TodayViewModel
  let today: DateInterval?

  var body: some View {
    let metric = HealthCardMetric.sleepHeartRate
    ScrollView {
      VStack(alignment: .leading, spacing: AppSpacing.regular) {
        if model.phase != .ready {
          TodayLoadStatusView(phase: model.phase)
        } else if let today, let interval = period.interval(endingAt: today.end, calendar: .current) {
          HealthTrendCard(
            content: .sleepHeartRate(model.sleepHeartRate),
            interval: interval,
            calendar: .current,
            defaultSummary: .latest
          )
        } else {
          Text(.todayHealthReadFailedAutoRetry)
            .foregroundStyle(AppColors.secondaryText)
        }
        TodayMetricAbout(metric: metric, title: metric.localizedTitle)
          .tint(metric.tintColor)
      }
      .healthPageContent()
    }
    .scrollIndicators(.never, axes: .vertical)
    .safeAreaInset(edge: .top, spacing: 0) {
      TrendsPeriodPicker(period: $period)
    }
    .background(AppColors.groupedBackground)
    .navigationTitle(Text(metric.localizedTitle))
    .navigationBarTitleDisplayMode(.inline)
  }
}
