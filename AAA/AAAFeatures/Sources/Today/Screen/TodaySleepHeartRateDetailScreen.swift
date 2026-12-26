import AAGComponents
import AAODesignSystem
import SwiftUI

/// The daily median belongs to a wake date. Show the same nightly values as Trends,
/// never an intraday chart of all heart rate samples.
struct TodaySleepHeartRateDetailScreen: View {
  @Environment(\.calendar) private var calendar
  @State private var period = TrendsPeriod.thirtyDays
  let model: TodayViewModel

  var body: some View {
    let metric = HealthCardMetric.sleepHeartRate
    ScrollView {
      VStack(alignment: .leading, spacing: AppSpacing.regular) {
        if model.phase != .ready {
          TodayLoadStatusView(phase: model.phase)
        } else if let end = model.clock.day.interval?.end,
                  let interval = period.interval(endingAt: end, calendar: calendar)
        {
          HealthTrendCard(
            content: .sleepHeartRate(model.sleepHeartRate),
            interval: interval,
            calendar: calendar,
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
