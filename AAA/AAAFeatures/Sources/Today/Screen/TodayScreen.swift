import AAGComponents
import AAODesignSystem
import SwiftUI
#if AABDEVELOP
  import AABDevelop
#endif

struct TodayScreen: View {
  let model: TodayViewModel
  let today: DateInterval?

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(spacing: AppSpacing.regular) {
          if model.phase == .ready {
            TodaySleepCard(model: model)
            TodayHealthMetricCard(
              metrics: [.measurement(.restingHeartRate), .sleepHeartRate, .measurement(.heartRateVariability)],
              model: model,
              today: today
            )
            TodayHealthMetricCard(metrics: [.measurement(.bloodOxygen)], model: model, today: today)
            TodayHealthMetricCard(metrics: [.measurement(.respiratoryRate)], model: model, today: today)
            TodayHealthMetricCard(metrics: [.measurement(.heartRate)], model: model, today: today)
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
          switch destination {
          case .sleep:
            TodaySleepDetailScreen(model: model)
          case .metric(.sleepHeartRate):
            TodaySleepHeartRateDetailScreen(model: model, today: today)
          case let .metric(.measurement(metric)):
            TodayMetricDetailScreen(metric: metric, model: model, day: today)
          }
        }
    }
  }
}
