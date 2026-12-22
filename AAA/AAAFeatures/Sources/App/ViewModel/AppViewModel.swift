import AACUseCases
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
  let longevity = LongevityViewModel()
  private var timeZoneID = Calendar.current.timeZone.identifier
  private let observeHealthChanges = ObserveHealthChanges()

  var showsLaunchScreen: Bool {
    history.isInitialLoad && today.phase == .loading
  }

  init() {
    history = HealthRefreshCoordinator()
    today = TodayViewModel(refresh: history)
  }

  /// Invalidate only affected six-month summaries. The page reads them when visible.
  func refresh(id: UUID) async {
    if id == history.loadID, case let .changes(changes) = history.pendingRequest {
      longevity.invalidate(changes)
    }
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
      history.revalidate()
    }
  }

  func suspend() {
    isSuspended = true
    history.suspend()
    longevity.reset()
  }

  func observeForeground() async {
    guard !Task.isCancelled else {
      return
    }
    history.beginHealthObservation()
    async let calendar: Void = observeCalendarChanges()
    await observeHealthChanges { [history] changes in
      history.receiveHealthChange(changes)
    }
    await calendar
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
      _ = updateCalendar()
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
    today.calendarDidChange()
    trends.calendarDidChange()
    longevity.reset()
    history.revalidate()
    return true
  }
}
