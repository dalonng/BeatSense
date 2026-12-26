import AACUseCases
import AANModels
import Foundation
import Observation

/// One refresh per scene, independent of tab visibility. SwiftUI owns and cancels the task.
@MainActor
@Observable
final class HealthRefreshCoordinator {
  private(set) var isLoading = true
  private(set) var loadID = UUID()
  private(set) var canObserveHealthChanges = false
  private(set) var healthChangeID: UUID?
  @ObservationIgnored private var activeLoadToken: UUID?
  @ObservationIgnored private(set) var pendingRequest = RefreshHealthHistory.Request.automatic
  private var trigger = TodayLoadPerformance.Trigger.initial
  @ObservationIgnored private var pendingChanges: Set<HealthChange> = []
  @ObservationIgnored private var observerFilter = HealthChangeDeliveryFilter()
  @ObservationIgnored private var schedule = HealthSyncSchedule.newWindow

  let performance = TodayLoadPerformance.Window()
  let clock: AppClock
  private let refreshHealthHistory = RefreshHealthHistory()

  init(clock: AppClock) {
    self.clock = clock
  }

  var isInitialLoad: Bool {
    isLoading && trigger == .initial
  }

  var isPreviewOnly: Bool {
    if case .preview = schedule {
      return true
    }
    return false
  }

  func requireHistory() {
    guard isPreviewOnly || schedule.needsPreview else {
      return
    }
    // Once the preview was accepted its task will exit, even if finishLoad has not run yet.
    let needsNewLoad = isPreviewOnly || !isLoading
    schedule = .required
    if needsNewLoad {
      revalidate()
    }
  }

  func invalidateReadings() {
    // A rollback can invalidate a window even when the previous cutoff still falls within the hour.
    schedule = .required
  }

  func revalidate() {
    discardPendingHealthRefresh()
    pendingRequest = .automatic
    trigger = .revalidation
    isLoading = true
    loadID = UUID()
  }

  func suspend() {
    activeLoadToken = nil
    trigger = .revalidation
    isLoading = false
    canObserveHealthChanges = false
    discardPendingHealthRefresh()
    observerFilter.reset()
    pendingRequest = .automatic
  }

  func beginHealthObservation() {
    observerFilter.beginObservation()
  }

  func receiveHealthChange(_ changes: Set<HealthChange>) {
    guard !Task.isCancelled, !changes.isEmpty else {
      return
    }
    let actionable = observerFilter.actionableChanges(from: changes, canObserve: canObserveHealthChanges)
    guard !actionable.isEmpty else {
      return
    }
    pendingChanges.formUnion(actionable)
    healthChangeID = UUID()
  }

  func refreshAfterHealthChange(id: UUID, debounce: Duration = .milliseconds(500)) async {
    do {
      try await Task.sleep(for: debounce)
    } catch {
      return
    }
    guard id == healthChangeID, canObserveHealthChanges, !Task.isCancelled else {
      return
    }
    healthChangeID = nil
    schedulePendingChanges()
  }

  func discardPendingHealthRefresh() {
    if !pendingChanges.isEmpty || pendingRequest != .automatic {
      schedule = .required
    }
    healthChangeID = nil
    pendingChanges.removeAll()
  }

  func load(
    id: UUID, context: HealthDateContext, onUpdate: @MainActor (RefreshHealthHistory.Update) -> Void
  ) async {
    guard id == loadID, !Task.isCancelled else {
      return
    }
    let token = UUID()
    activeLoadToken = token
    defer { finishLoad(id: id, token: token) }

    func isCurrent() -> Bool {
      isCurrentLoad(id: id, token: token)
    }

    let request = pendingRequest
    observerFilter.beginRefresh(for: request)
    isLoading = true

    await performance.measure(id: token, trigger: trigger, isCurrent: isCurrent) { attempt in
      var snapshot: TodayHealthSnapshot?
      if schedule.needsPreview {
        snapshot = await refreshHealthHistory.previewToday(context: context, loadID: token)
      }
      guard !Task.isCancelled, isCurrent() else {
        return
      }
      let lastSync = request == .automatic ? UserDefaults.standard.lastHealthSync : nil
      let reused = resumeIfRecent(in: context, snapshot: snapshot, lastSync: lastSync)
      if let snapshot {
        onUpdate(.snapshot(snapshot))
        attempt.record(.snapshot(snapshot))
      }
      if reused {
        attempt.recordReuse()
        return
      }

      await synchronize(request, context: context, token: token, isCurrent: isCurrent) { update in
        apply(update)
        onUpdate(update)
        attempt.record(update)
      }
    }
  }

  private func synchronize(
    _ request: RefreshHealthHistory.Request, context: HealthDateContext, token: UUID,
    isCurrent: @MainActor () -> Bool, onUpdate: @MainActor (RefreshHealthHistory.Update) -> Void
  ) async {
    let previous = schedule
    schedule = .required
    let saved = await refreshHealthHistory(
      request, context: context, loadID: token, isCurrent: isCurrent, onUpdate: onUpdate
    )
    guard !Task.isCancelled, isCurrent() else {
      return
    }
    schedule = previous.afterSync(request, context: context, snapshot: saved)
    if request == .automatic, case .verified = schedule {
      UserDefaults.standard.lastHealthSync = context
    }
  }

  private func isCurrentLoad(id: UUID, token: UUID) -> Bool {
    guard id == loadID, token == activeLoadToken else {
      return false
    }
    // A read can finish after midnight before the run loop delivers the calendar notification.
    clock.reconcile()
    return id == loadID
  }

  func resumeIfRecent(
    in context: HealthDateContext, snapshot: TodayHealthSnapshot?, lastSync: HealthDateContext?
  ) -> Bool {
    guard let reusable = schedule.reusingReadings(in: context, snapshot: snapshot, lastSync: lastSync) else {
      return false
    }
    schedule = reusable
    observerFilter.reuseReadings()
    canObserveHealthChanges = true
    return true
  }

  func apply(_ update: RefreshHealthHistory.Update) {
    switch update {
    case .readingMeasurements:
      canObserveHealthChanges = true
    case .failed:
      canObserveHealthChanges = false
      observerFilter.endRefresh()
      discardPendingHealthRefresh()
    case .sleep, .sleepFailed:
      observerFilter.complete(.sleep)
    case let .measurement(metric, _):
      observerFilter.complete(.measurement(metric))
    case .snapshot, .synchronized, .sleepHeartRate:
      break
    }
  }

  private func finishLoad(id: UUID, token: UUID) {
    guard token == activeLoadToken else {
      return
    }
    activeLoadToken = nil
    observerFilter.endRefresh()
    guard id == loadID else {
      return
    }
    isLoading = false
    pendingRequest = .automatic
    schedulePendingChanges()
  }

  /// Keep the union while a sync is in flight. Losing a type here would strand its anchor until activation.
  private func schedulePendingChanges() {
    guard !isLoading, healthChangeID == nil, canObserveHealthChanges,
          !pendingChanges.isEmpty, !Task.isCancelled
    else {
      return
    }
    let changes = pendingChanges
    pendingChanges.removeAll()
    pendingRequest = .changes(changes)
    trigger = .healthChange
    isLoading = true
    loadID = UUID()
  }
}

/// Filters the initial baseline callback that HealthKit sends when an HKObserverQuery starts.
struct HealthChangeDeliveryFilter: Sendable {
  private var inFlight: Set<HealthChange> = []
  private var settled: Set<HealthChange> = []
  private var observationStart: ContinuousClock.Instant?
  private var reused = false

  mutating func beginObservation() {
    settled.removeAll()
    observationStart = .now
  }

  mutating func beginRefresh(for request: RefreshHealthHistory.Request) {
    reused = false
    inFlight = Self.expectedChanges(for: request)
  }

  mutating func reuseReadings() {
    // On a cache hit the load can finish before the observers deliver their registration callbacks.
    reused = true
  }

  mutating func complete(_ change: HealthChange) {
    inFlight.remove(change)
  }

  mutating func endRefresh() {
    inFlight.removeAll()
  }

  mutating func reset() {
    self = Self()
  }

  mutating func actionableChanges(
    from incoming: Set<HealthChange>,
    canObserve: Bool
  ) -> Set<HealthChange> {
    var actionable: Set<HealthChange> = []
    let registering = reused && observationStart.map { $0.duration(to: .now) < .milliseconds(500) } == true
    for change in incoming {
      // Registration may overlap a refresh or arrive just after a preview. Later events always pass.
      let isInitialDelivery = settled.insert(change).inserted
      guard canObserve else {
        continue
      }
      if isInitialDelivery, inFlight.contains(change) || registering {
        continue
      }
      actionable.insert(change)
    }
    return actionable
  }

  private static func expectedChanges(for request: RefreshHealthHistory.Request) -> Set<HealthChange> {
    switch request {
    case .automatic:
      var all = Set(TodayHealthMetric.allCases.map(HealthChange.measurement))
      all.insert(.sleep)
      return all
    case let .changes(changes):
      return changes
    }
  }
}
