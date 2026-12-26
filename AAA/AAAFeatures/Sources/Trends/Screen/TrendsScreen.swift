import AACUseCases
import AAGComponents
import AAODesignSystem
import SwiftUI

struct TrendsScreen: View {
  @Environment(\.locale) private var locale
  @Environment(\.scenePhase) private var scenePhase
  @State private var period = TrendsPeriod.thirtyDays

  let model: TrendsViewModel

  var body: some View {
    let loadID = scenePhase == .background ? nil : model.loadID
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: AppSpacing.regular) {
          switch model.phase {
          case .loading:
            HealthLoadStatusView(.loading(.todayHealthLoading))
          case .failed:
            HealthLoadStatusView(.failed)
          case let .ready(snapshot):
            let interval = period.interval(endingAt: snapshot.interval.end, calendar: snapshot.calendar)
              ?? snapshot.interval
            Text(dateRange(interval, calendar: snapshot.calendar))
              .font(.subheadline)
              .foregroundStyle(AppColors.secondaryText)

            HealthTrendCard(
              content: .sleepDuration(model.sleepDuration),
              interval: interval,
              calendar: snapshot.calendar,
              connectsGaps: true
            )
            ForEach(HealthCardMetric.trendOrder, id: \.self) { card in
              switch card {
              case let .measurement(metric):
                HealthTrendCard(
                  content: .measurement(
                    metric, series: snapshot.series[metric] ?? .failed, baseline: snapshot.baselines[metric]
                  ),
                  interval: interval,
                  calendar: snapshot.calendar,
                  connectsGaps: true,
                  isLoading: model.isLoading,
                  retryRead: model.synchronized.contains(metric) ? model.retryRead : nil
                )
              case .sleepHeartRate:
                HealthTrendCard(
                  content: .sleepHeartRate(model.sleepHeartRate),
                  interval: interval,
                  calendar: snapshot.calendar
                )
              }
            }
          }
        }
        .healthPageContent(alignment: .leading)
      }
      .safeAreaInset(edge: .top, spacing: 0) {
        TrendsPeriodPicker(period: $period)
      }
      .background(AppColors.groupedBackground)
      .navigationTitle(Text(.tabTrends))
      .navigationBarTitleDisplayMode(.inline)
    }
    .task(id: loadID) {
      guard let loadID else {
        return
      }
      await model.load(id: loadID)
    }
  }

  private func dateRange(_ interval: DateInterval, calendar: Calendar) -> String {
    let today = calendar.startOfDay(for: interval.end - 1)
    return (interval.start ..< today).formatted(
      Date.IntervalFormatStyle(
        date: .abbreviated,
        time: .omitted,
        locale: locale,
        calendar: calendar,
        timeZone: calendar.timeZone
      )
    )
  }
}
