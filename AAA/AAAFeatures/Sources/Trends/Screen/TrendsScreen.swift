import AACUseCases
import AAGComponents
import AANModels
import AAODesignSystem
import SwiftUI

struct TrendsScreen: View {
  @Environment(\.locale) private var locale
  @Environment(\.scenePhase) private var scenePhase
  @State private var period = TrendsPeriod.thirtyDays

  let model: TrendsViewModel
  let connect: @MainActor () -> Void

  var body: some View {
    let loadID = scenePhase == .background ? nil : model.loadID
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: AppSpacing.regular) {
          if case let .ready(snapshot) = model.phase {
            let interval = period.interval(endingAt: snapshot.interval.end, calendar: snapshot.calendar)
              ?? snapshot.interval
            Text(dateRange(interval, calendar: snapshot.calendar))
              .font(.subheadline)
              .foregroundStyle(AppColors.secondaryText)

            ForEach(TodayHealthMetric.allCases, id: \.self) { metric in
              HealthTrendCard(
                content: .measurement(
                  metric, series: snapshot.series[metric] ?? .failed, baseline: snapshot.baselines[metric]
                ),
                interval: interval,
                calendar: snapshot.calendar,
                isLoading: model.isLoading,
                retryRead: model.synchronized.contains(metric) ? model.retryRead : nil
              )
              if metric == .restingHeartRate {
                HealthTrendCard(
                  content: .sleepHeartRate(model.sleepHeartRate),
                  interval: interval,
                  calendar: snapshot.calendar
                )
              }
            }
          } else if let connectionStatus {
            HealthConnectionStatusView(connectionStatus)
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

  private var connectionStatus: HealthConnectionStatus? {
    switch model.phase {
    case .loading: .loading(.todayHealthLoading)
    case .needsConnection: .needsConnection(description: .trendsConnectDescription, connect: connect)
    case .unavailable: .unavailable
    case .restricted: .restricted
    case .failed: .failed
    case .ready: nil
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
