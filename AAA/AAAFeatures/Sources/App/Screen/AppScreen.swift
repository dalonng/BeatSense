import AAODesignSystem
import SwiftUI

public struct AppScreen: View {
  @Environment(\.scenePhase) private var scenePhase
  @State private var access = HealthAccessViewModel()
  @State private var launchTimedOut = false

  public init() {}

  public var body: some View {
    let check = access.check
    ZStack {
      switch access.phase {
      case .checking:
        if launchTimedOut {
          ProgressView(.onboardingChecking)
        } else {
          launchScreen
        }
      case let .onboarding(reason):
        HealthOnboardingScreen(reason: reason, isChecking: check != nil, proceed: access.continueOnboarding)
          .onAppear { launchTimedOut = true }
      case let .connected(model):
        tabs(model)
      }
    }
    .tint(AppColors.tint)
    .task(id: check) {
      if let check {
        await access.run(check)
      }
    }
    .task(id: check) {
      // HealthKit can be slow to respond after a reboot. Never time out a person's choice on the sheet.
      guard let check, !check.requestAccess else {
        return
      }
      do {
        try await Task.sleep(for: .seconds(15))
        access.finish(.blocked(.failed), for: check)
      } catch {
        // Completing or superseding this check cancels the deadline.
      }
    }
    .onChange(of: scenePhase, initial: true) { _, phase in
      switch phase {
      case .active: access.activate()
      case .background: access.suspend()
      case .inactive:
        if case .connected = access.phase {
          access.suspend()
        }
      @unknown default: access.suspend()
      }
    }
  }

  private func tabs(_ model: AppViewModel) -> some View {
    let active = scenePhase == .active && !model.isSuspended && access.check == nil
    let loadID = active ? model.history.loadID : nil
    let changeID = active ? model.history.healthChangeID : nil
    let showLaunch = !launchTimedOut && model.showsLaunchScreen
    return tabContent(model, active: active)
      .background(AppColors.background.ignoresSafeArea())
      .allowsHitTesting(active && !showLaunch)
      .accessibilityHidden(!active || showLaunch)
      .overlay {
        if showLaunch {
          launchScreen
        } else if !active {
          // Preserve navigation while concealing prior readings until revalidation finishes.
          AppColors.background.ignoresSafeArea()
            .overlay { ProgressView(.onboardingChecking) }
        }
      }
      .task(id: loadID) {
        if let loadID {
          await access.refresh(id: loadID)
        }
      }
      .task(id: active ? model.currentDay : nil) {
        if active {
          await model.today.loadHealthReferences()
          await model.today.loadSleepRecommendation()
        }
      }
      .task(id: changeID) {
        if let changeID {
          await model.history.refreshAfterHealthChange(id: changeID)
        }
      }
      .task(id: active ? model.longevity.effortObservationID : nil) {
        if active, let id = model.longevity.effortObservationID {
          await model.longevity.observeEffort(id: id)
        }
      }
      .task(id: active) {
        if active {
          await model.observeForeground()
        }
      }
  }

  private func tabContent(_ model: AppViewModel, active: Bool) -> some View {
    TabView {
      Tab(.tabToday, systemImage: "heart.fill") {
        TodayScreen(model: model.today, today: model.currentDay)
      }

      Tab(.tabTrends, systemImage: "chart.bar.fill") {
        TrendsScreen(model: model.trends)
      }

      Tab(.tabLongevity, systemImage: "hourglass") {
        LongevityScreen(
          model: model.longevity, active: active,
          recommendedSleepHours: model.today.recommendedSleepDuration?.hours
        )
      }

      Tab(.tabHealthInsights, systemImage: "text.book.closed.fill") {
        HealthInsightsScreen()
      }
    }
  }

  private var launchScreen: some View {
    Color("LaunchBackground", bundle: .main)
      .overlay { Image(decorative: "LaunchMark", bundle: .main) }
      .ignoresSafeArea()
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(Text(.onboardingChecking))
      .task {
        do {
          try await Task.sleep(for: .seconds(1))
          launchTimedOut = true
        } catch {
          // The window has a result to display.
        }
      }
  }
}
