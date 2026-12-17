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
            TodayHealthMetricCard(metrics: [.restingHeartRate, .heartRateVariability], model: model, today: today)
            TodayHealthMetricCard(metrics: [.bloodOxygen], model: model, today: today)
            TodayHealthMetricCard(metrics: [.respiratoryRate], model: model, today: today)
            TodayHealthMetricCard(metrics: [.heartRate], model: model, today: today)
          } else {
            TodayAppleHealthSection(model: model)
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
          case let .metric(metric):
            TodayMetricDetailScreen(metric: metric, model: model, day: today)
          }
        }
    }
  }
}
