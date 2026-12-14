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
    let loadID = scenePhase == .background ? nil : model.history.loadID
    let changeID = scenePhase == .active ? model.history.healthChangeID : nil
    TabView {
      Tab(.tabToday, systemImage: "heart.fill") {
        TodayScreen(model: model.today, today: model.currentDay)
      }

      Tab(.tabTrends, systemImage: "chart.bar.fill") {
        TrendsScreen(
          model: model.trends, connect: { model.history.reload(.connect(.measurements)) },
          reload: { model.history.reload(.refresh) }
        )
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
    .task(id: loadID) {
      if let loadID {
        await model.refresh(id: loadID)
      }
    }
    .task(id: changeID) {
      if let changeID {
        await model.history.refreshAfterHealthChange(id: changeID)
      }
    }
    .task(id: scenePhase == .active) {
      guard scenePhase == .active else {
        return
      }
      await model.observeForeground()
    }
    .onChange(of: scenePhase) { _, phase in
      if phase == .background {
        model.history.suspend()
        model.today.hideReadings()
        model.trends.hideReadings()
      } else if phase == .active {
        model.revalidateReadings()
      } else {
        model.history.discardPendingHealthRefresh()
      }
    }
  }
}
