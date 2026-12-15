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
  let reload: @MainActor () -> Void

  var body: some View {
    let loadID = scenePhase == .background ? nil : model.loadID
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: AppSpacing.regular) {
          if case let .ready(snapshot) = model.phase {
            let interval = visibleInterval(in: snapshot)
            Text(dateRange(interval, calendar: snapshot.calendar))
              .font(.subheadline)
              .foregroundStyle(AppColors.secondaryText)

            ForEach(TodayHealthMetric.allCases, id: \.self) { metric in
              HealthTrendCard(
                metric: metric,
                series: snapshot.series[metric] ?? .failed,
                baseline: snapshot.baselines[metric],
                interval: interval,
                calendar: snapshot.calendar,
                isLoading: model.isLoading,
                retry: reload
              )
            }
          } else if let connectionStatus {
            HealthConnectionStatusView(connectionStatus)
          }
        }
        .healthPageContent(alignment: .leading)
      }
      .safeAreaInset(edge: .top, spacing: 0) {
        Picker(selection: $period) {
          ForEach(TrendsPeriod.allCases, id: \.self) { period in
            Text(period.label)
              .tag(period)
          }
        } label: {
          Text(.trendsDateRange)
        }
        .healthPeriodPickerStyle()
      }
      .background(AppColors.groupedBackground)
      .navigationTitle(Text(.tabTrends))
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        if case .ready = model.phase {
          ToolbarItem(placement: .topBarTrailing) {
            Button(action: reload) {
              Label(.todayHealthRefresh, systemImage: "arrow.clockwise")
                .labelStyle(.iconOnly)
            }
            .accessibilityValue(Text(.todayHealthLoading), isEnabled: model.isLoading)
            .disabled(model.isLoading)
          }
        }
      }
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
    case .failed: .failed(retry: reload)
    case .ready: nil
    }
  }

  private func visibleInterval(in snapshot: RefreshHealthTrends.Snapshot) -> DateInterval {
    let interval = snapshot.interval
    let calendar = snapshot.calendar
    guard period == .sevenDays,
          let firstDay = calendar.date(byAdding: .day, value: -period.rawValue, to: interval.end)
    else {
      return interval
    }
    return DateInterval(start: calendar.startOfDay(for: firstDay), end: interval.end)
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
