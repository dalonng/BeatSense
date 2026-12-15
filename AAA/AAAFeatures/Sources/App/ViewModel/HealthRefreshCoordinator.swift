import AACUseCases
import AANModels
import AARFoundation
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

  private let windowStart = ContinuousClock.now
  private let refreshHealthHistory = RefreshHealthHistory()
  private let launchManager: LaunchManager

  var isInitialLoad: Bool {
    isLoading && trigger == .initial
  }

  /// Background revalidations and observer updates refresh silently without spinning the toolbar button.
  var showsRefreshIndicator: Bool {
    guard isLoading else {
      return false
    }
    return switch trigger {
    case .initial, .manual, .connect: true
    case .revalidation, .healthChange: false
    }
  }

  init(launchManager: LaunchManager) {
    self.launchManager = launchManager
  }

  func revalidate() {
    discardPendingHealthRefresh()
    if case .changes = pendingRequest {
      pendingRequest = .automatic
    }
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
    healthChangeID = nil
    pendingChanges.removeAll()
  }

  func load(id: UUID, onUpdate: @MainActor (RefreshHealthHistory.Update) -> Void) async {
    guard id == loadID, !Task.isCancelled else {
      return
    }
    let token = UUID()
    activeLoadToken = token
    var performance = TodayLoadPerformance(id: token, trigger: trigger)
    defer {
      performance.finish(windowStart: windowStart, isCurrent: id == loadID && token == activeLoadToken)
      finishLoad(id: id, token: token)
    }

    let request = pendingRequest
    // Activation after the permission sheet can supersede this read. Carry the user's
    // backfill request into that refresh without presenting the permission sheet again.
    if case .connect = pendingRequest {
      pendingRequest = .refresh
    }
    observerFilter.beginRefresh(for: request)
    isLoading = true

    await refreshHealthHistory(
      request,
      loadID: token,
      restoreSnapshot: trigger == .initial,
      isCurrent: { id == loadID && token == activeLoadToken },
      onUpdate: { update in
        apply(update)
        onUpdate(update)
        performance.record(update)
      }
    )
  }

  func apply(_ update: RefreshHealthHistory.Update) {
    switch update {
    case .readingMeasurements:
      canObserveHealthChanges = true
    case .needsAuthorization, .unavailable, .restricted, .failed:
      canObserveHealthChanges = false
      observerFilter.endRefresh()
      discardPendingHealthRefresh()
    case .sleep, .sleepFailed:
      observerFilter.complete(.sleep)
      recheckSleepHistoryIfRequested()
    case .sleepNeedsAuthorization:
      observerFilter.complete(.sleep)
    case let .measurement(metric, _):
      observerFilter.complete(.measurement(metric))
    case .snapshot, .synchronized:
      break
    }
  }

  private func recheckSleepHistoryIfRequested() {
    switch pendingRequest {
    case .refresh:
      pendingRequest = .automatic
    case let .changes(changes) where changes.contains(.sleep):
      break
    default:
      return
    }
    launchManager.recheck(LoadSleepHistory.self)
  }

  func reload(_ request: RefreshHealthHistory.Request) {
    guard !isLoading else {
      return
    }
    pendingRequest = request
    trigger = switch request {
    case .automatic, .changes: .healthChange
    case .refresh: .manual
    case .connect: .connect
    }
    isLoading = true
    loadID = UUID()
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
    reload(.changes(changes))
  }
}

/// Filters the initial baseline callback that HealthKit sends when an HKObserverQuery starts.
struct HealthChangeDeliveryFilter: Sendable {
  private var inFlight: Set<HealthChange> = []
  private var settled: Set<HealthChange> = []

  mutating func beginObservation() {
    settled.removeAll()
  }

  mutating func beginRefresh(for request: RefreshHealthHistory.Request) {
    inFlight = Self.expectedChanges(for: request)
  }

  mutating func complete(_ change: HealthChange) {
    inFlight.remove(change)
  }

  mutating func endRefresh() {
    inFlight.removeAll()
  }

  mutating func reset() {
    inFlight.removeAll()
    settled.removeAll()
  }

  mutating func actionableChanges(
    from incoming: Set<HealthChange>,
    canObserve: Bool
  ) -> Set<HealthChange> {
    var actionable: Set<HealthChange> = []
    for change in incoming {
      // Absorb the first callback per observation session when the active refresh is still reading
      // that type, while preserving later callbacks and never dropping the first event for an empty type.
      let isInitialDelivery = settled.insert(change).inserted
      guard canObserve else {
        continue
      }
      if isInitialDelivery, inFlight.contains(change) {
        continue
      }
      actionable.insert(change)
    }
    return actionable
  }

  private static func expectedChanges(for request: RefreshHealthHistory.Request) -> Set<HealthChange> {
    switch request {
    case .automatic, .refresh, .connect(.all):
      var all = Set(TodayHealthMetric.allCases.map(HealthChange.measurement))
      all.insert(.sleep)
      return all
    case .connect(.measurements):
      return Set(TodayHealthMetric.allCases.map(HealthChange.measurement))
    case .connect(.heartRate):
      return [.measurement(.heartRate)]
    case .connect(.sleep):
      return [.sleep]
    case let .changes(changes):
      return changes
    }
  }
}
