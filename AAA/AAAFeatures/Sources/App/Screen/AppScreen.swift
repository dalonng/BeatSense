import AAODesignSystem
import SwiftUI

public struct AppScreen: View {
  @Environment(\.scenePhase) private var scenePhase
  @State private var access = HealthAccessViewModel()
  @State private var hasShownOnboarding = false

  public init() {}

  public var body: some View {
    let check = access.check
    let covered = showsPrivacyCover
    ZStack {
      switch access.phase {
      case .checking:
        if !covered {
          LaunchScreen()
        }
      case let .onboarding(reason):
        HealthOnboardingScreen(reason: reason, isChecking: check != nil, proceed: access.continueOnboarding)
          .onAppear { hasShownOnboarding = true }
      case let .connected(model):
        tabs(model, active: !covered)
      }
      if covered {
        LaunchScreen()
      }
    }
    .allowsHitTesting(!covered)
    .accessibilityHidden(covered)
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

  private var showsPrivacyCover: Bool {
    guard scenePhase == .active else {
      return true
    }
    guard case let .connected(model) = access.phase else {
      return false
    }
    // Keep the tabs mounted but concealed until foreground revalidation finishes.
    return model.isSuspended || access.check != nil
  }

  private func tabs(_ model: AppViewModel, active: Bool) -> some View {
    let loadID = active ? model.history.loadID : nil
    let trendsRead = active ? model.trends.pendingRead : nil
    let changeID = active ? model.history.healthChangeID : nil
    let showLaunch = active && !hasShownOnboarding && model.showsLaunchScreen
    return tabContent(model, active: active)
      .background(AppColors.background.ignoresSafeArea())
      .allowsHitTesting(!showLaunch)
      .accessibilityHidden(showLaunch)
      .overlay {
        if showLaunch {
          LaunchScreen()
        }
      }
      .task(id: loadID) {
        if let loadID {
          await access.refresh(id: loadID)
        }
      }
      .task(id: trendsRead) {
        switch trendsRead {
        case let .preview(revision): await model.trends.loadPreview(revision: revision)
        case let .verified(id): await model.trends.load(id: id)
        case nil: break
        }
      }
      .task(id: active ? model.clock.revision : nil) {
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
        TodayScreen(model: model.today)
          .environment(\.calendar, model.clock.day.calendar)
          .environment(\.timeZone, model.clock.day.calendar.timeZone)
      }

      Tab(.tabTrends, systemImage: "chart.bar.fill") {
        TrendsScreen(model: model.trends)
          .onAppear { model.history.requireHistory() }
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
}
