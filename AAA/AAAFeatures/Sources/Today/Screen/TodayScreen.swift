import AAGComponents
import AAODesignSystem
import SwiftUI
#if AABDEVELOP
  import AABDevelop
#endif

struct TodayScreen: View {
  let model: TodayViewModel

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(spacing: AppSpacing.regular) {
          if model.phase == .ready {
            TodaySleepCard(model: model)
            ForEach(HealthCardMetric.todayGroups, id: \.self) { metrics in
              TodayHealthMetricCard(metrics: metrics, model: model, today: model.clock.day.interval)
            }
          } else {
            TodayLoadStatusView(phase: model.phase)
          }
        }
        .healthPageContent()
      }
      .scrollIndicators(.never, axes: .vertical)
      .background(AppColors.groupedBackground)
      .navigationTitle(Text(.tabToday))
      #if AABDEVELOP
        .modifier(DevelopDashboardEntry())
        .environment(model.refresh.performance.history)
      #endif
        .navigationDestination(for: TodayDestination.self) { destination in
          Group {
            switch destination {
            case .sleep:
              TodaySleepDetailScreen(model: model)
            case .metric(.sleepHeartRate):
              TodaySleepHeartRateDetailScreen(model: model)
            case let .metric(.measurement(metric)):
              TodayMetricDetailScreen(metric: metric, model: model)
            }
          }
          .onAppear { model.refresh.requireHistory() }
        }
    }
    .environment(\.healthReferences, model.healthReferences)
  }
}
