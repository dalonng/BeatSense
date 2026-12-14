import AACUseCases
import AAKHealthKit
import AARFoundation
import Dependencies
import Foundation
import Observation

@MainActor
@Observable
final class AppViewModel {
  private(set) var currentDay = Calendar.current.dateInterval(of: .day, for: .now)
  private(set) var isSuspended = false
  @ObservationIgnored private var hasActivated = false

  let history: HealthRefreshCoordinator
  let today: TodayViewModel
  let trends = TrendsViewModel()
  private var timeZoneID = Calendar.current.timeZone.identifier
  @ObservationIgnored @Dependency(\.appleHealthClient) private var appleHealth
  private let launchManager: LaunchManager

  var showsLaunchScreen: Bool {
    history.isInitialLoad && today.phase == .loading
  }

  init(launchManager: LaunchManager) {
    self.launchManager = launchManager
    history = HealthRefreshCoordinator(launchManager: launchManager)
    today = TodayViewModel(refresh: history)
  }

  /// A single foreground task drives both tabs, even when neither tab is on screen.
  func refresh(id: UUID) async {
    await history.load(id: id) { update in
      today.apply(update)
      trends.apply(update)
    }
  }

  func activate() {
    // The initial task can already be running while the scene is inactive.
    // Only subsequent activations need a new identity (including a return from Settings).
    let needsRefresh = hasActivated || isSuspended
    hasActivated = true
    isSuspended = false
    if !updateCalendar(), needsRefresh {
      revalidateReadings()
    }
  }

  func suspend() {
    isSuspended = true
    history.suspend()
    today.hideReadings()
    trends.hideReadings()
  }

  private func revalidateReadings() {
    trends.hideReadings()
    today.hideReadings()
    history.revalidate()
  }

  func observeForeground() async {
    guard !Task.isCancelled else {
      return
    }
    async let calendar: Void = observeCalendarChanges()
    async let samples: Void = observeHealthChanges()
    // The first backfill belongs to the app. Later activations retry incomplete or outdated imports.
    if !launchManager.start() {
      launchManager.recheck(LoadSleepHistory.self)
    }
    await calendar
    await samples
  }

  private func observeHealthChanges() async {
    do {
      try await appleHealth.observeSampleChanges { changes in
        await self.history.receiveHealthChange(changes)
      }
    } catch {
      if !Task.isCancelled {
        AppLogging.logger(category: "App").error("Health observation failed with code \((error as NSError).code).")
      }
    }
  }

  private func observeCalendarChanges() async {
    let center = NotificationCenter.default
    let (changes, continuation) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
    let day = center.addObserver(of: Calendar.self, for: .calendarDayChanged) { _ in
      continuation.yield()
    }
    let timeZone = center.addObserver(of: TimeZone.self, for: .systemTimeZoneDidChange) { _ in
      continuation.yield()
    }
    let clock = center.addObserver(of: Date.self, for: .systemClockDidChange) { _ in
      continuation.yield()
    }
    defer {
      center.removeObserver(day)
      center.removeObserver(timeZone)
      center.removeObserver(clock)
      continuation.finish()
    }

    for await _ in changes {
      guard !Task.isCancelled else {
        return
      }
      if updateCalendar() {
        launchManager.recheck(LoadSleepHistory.self)
      }
    }
  }

  private func updateCalendar() -> Bool {
    let calendar = Calendar.current
    let day = calendar.dateInterval(of: .day, for: .now)
    guard currentDay != day || timeZoneID != calendar.timeZone.identifier else {
      return false
    }
    currentDay = day
    timeZoneID = calendar.timeZone.identifier
    revalidateReadings()
    return true
  }
}
