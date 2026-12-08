import AAODesignSystem
import AARFoundation
import SwiftUI

public struct AppScreen: View {
  @Environment(\.scenePhase) private var scenePhase
  @State private var model: AppViewModel

  public init(launchManager: LaunchManager) {
    _model = State(initialValue: AppViewModel(launchManager: launchManager))
  }

  public var body: some View {
    TabView {
      Tab(.tabToday, systemImage: "heart.fill") {
        TodayScreen(model: model.today, healthChangeID: model.healthChangeID, today: model.currentDay)
      }

      Tab(.tabTrends, systemImage: "chart.bar.fill") {
        TrendsScreen(model: model.trends)
      }

      Tab(.tabLongevity, systemImage: "hourglass") {
        Color.clear
      }

      Tab(.tabHealthInsights, systemImage: "text.book.closed.fill") {
        Color.clear
      }
    }
    .background(AppColors.background.ignoresSafeArea())
    .tint(AppColors.tint)
    .task(id: scenePhase == .active) {
      guard scenePhase == .active else {
        return
      }
      await model.observeForeground()
    }
    .onChange(of: scenePhase) { _, phase in
      if phase == .background {
        model.trends.hideReadings()
      } else if phase == .active {
        model.trends.revalidate()
      }
    }
  }
}
