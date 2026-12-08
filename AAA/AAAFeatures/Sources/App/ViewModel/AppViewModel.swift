import AACUseCases
import AAKHealthKit
import AARFoundation
import Dependencies
import Foundation
import Observation

@MainActor
@Observable
final class AppViewModel {
  private(set) var healthChangeID: UUID?
  private(set) var currentDay = Calendar.current.dateInterval(of: .day, for: .now)

  let today: TodayViewModel
  let trends = TrendsViewModel()
  private var timeZoneID = Calendar.current.timeZone.identifier
  @ObservationIgnored @Dependency(\.appleHealthClient) private var appleHealth
  private let launchManager: LaunchManager

  init(launchManager: LaunchManager) {
    self.launchManager = launchManager
    today = TodayViewModel(launchManager: launchManager)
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
        for await _ in changes {
          guard !Task.isCancelled else {
            break
          }
          await self.receiveHealthChange()
        }
      }
    } catch {
      if !Task.isCancelled {
        AppLogging.logger(category: "App").error("Health observation failed with code \((error as NSError).code).")
      }
    }
  }

  private func receiveHealthChange() {
    healthChangeID = UUID()
    trends.receiveHealthChange()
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

    // Catch calendar changes that occurred while the scene was inactive.
    _ = updateCalendar()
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
    trends.revalidate()
    return true
  }
}
