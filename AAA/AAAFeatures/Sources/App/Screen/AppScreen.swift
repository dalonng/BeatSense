import AAODesignSystem
import AARFoundation
import SwiftUI

public struct AppScreen: View {
  @Environment(\.scenePhase) private var scenePhase
  @State private var model: AppViewModel
  @State private var launchTimedOut = false

  public init(launchManager: LaunchManager) {
    _model = State(initialValue: AppViewModel(launchManager: launchManager))
  }

  public var body: some View {
    let loadID = scenePhase == .background || model.isSuspended ? nil : model.history.loadID
    let changeID = scenePhase == .active ? model.history.healthChangeID : nil
    let showLaunch = !launchTimedOut && model.showsLaunchScreen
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
    .allowsHitTesting(!showLaunch)
    .accessibilityHidden(showLaunch)
    .overlay {
      if showLaunch {
        // Keep the tabs and their tasks mounted while matching the system launch screen.
        Color("LaunchBackground", bundle: .main)
          .overlay { Image(decorative: "LaunchMark", bundle: .main) }
          .ignoresSafeArea()
          .accessibilityElement(children: .ignore)
          .accessibilityLabel(Text(.todayHealthLoading))
          .task {
            // A slow authorization check must not keep the normal loading UI and tabs out of reach.
            do {
              try await Task.sleep(for: .seconds(1))
              launchTimedOut = true
            } catch {
              // The overlay went away as soon as Today had a state to present.
            }
          }
      }
    }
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
    .onChange(of: scenePhase, initial: true) { _, phase in
      if phase == .background {
        model.suspend()
      } else if phase == .active {
        model.activate()
      } else {
        model.history.discardPendingHealthRefresh()
      }
    }
  }
}
