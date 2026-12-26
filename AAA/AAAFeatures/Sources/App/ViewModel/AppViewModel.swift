import AACUseCases
import Foundation
import Observation

@MainActor
@Observable
final class AppViewModel {
  private(set) var isSuspended = false
  @ObservationIgnored private var hasActivated = false

  let clock: AppClock
  let history: HealthRefreshCoordinator
  let today: TodayViewModel
  let trends: TrendsViewModel
  let longevity: LongevityViewModel
  private let observeHealthChanges = ObserveHealthChanges()

  var showsLaunchScreen: Bool {
    history.isInitialLoad && today.phase == .loading
  }

  init() {
    let clock = AppClock()
    self.clock = clock
    history = HealthRefreshCoordinator(clock: clock)
    today = TodayViewModel(refresh: history)
    trends = TrendsViewModel(clock: clock)
    longevity = LongevityViewModel(clock: clock)
    clock.onChange = { [weak self] in self?.calendarDidChange() }
  }

  /// Invalidate only affected six-month summaries. The page reads them when visible.
  func refresh(id: UUID) async {
    guard !isSuspended, !Task.isCancelled, id == history.loadID else {
      return
    }
    let context = clock.captureContext()
    // A delayed midnight notification can turn a single health change into a complete revalidation.
    guard id == history.loadID else {
      return
    }
    if case let .changes(changes) = history.pendingRequest {
      longevity.invalidate(changes)
    }
    await history.load(id: id, context: context) { update in
      today.apply(update)
      trends.apply(update)
    }
  }

  func activate() {
    let needsRefresh = hasActivated || isSuspended
    hasActivated = true
    isSuspended = false
    let didInvalidate = clock.reconcile()
    // A changed clock has already scheduled the new load. Keep the initial launch task intact.
    if needsRefresh, !didInvalidate {
      history.revalidate()
    }
  }

  func suspend() {
    isSuspended = true
    history.suspend()
    longevity.reset()
  }

  func observeForeground() async {
    guard !Task.isCancelled, !isSuspended else {
      return
    }
    history.beginHealthObservation()
    async let calendar: Void = clock.observeChanges()
    await observeHealthChanges { [history] changes in
      history.receiveHealthChange(changes)
    }
    await calendar
  }

  private func calendarDidChange() {
    history.invalidateReadings()
    today.calendarDidChange()
    trends.calendarDidChange()
    longevity.reset()
    if !isSuspended {
      history.revalidate()
    }
  }
}
