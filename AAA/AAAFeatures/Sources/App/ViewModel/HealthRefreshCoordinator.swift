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

  private let windowStart = ContinuousClock.now
  private let refreshHealthHistory = RefreshHealthHistory()
  private let launchManager: LaunchManager

  var isInitialLoad: Bool {
    isLoading && trigger == .initial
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
    pendingRequest = .automatic
    refreshHealthHistory.discardReadings()
  }

  func receiveHealthChange(_ changes: Set<HealthChange>) {
    guard canObserveHealthChanges, !Task.isCancelled, !changes.isEmpty else {
      return
    }
    pendingChanges.formUnion(changes)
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
      discardPendingHealthRefresh()
    case .sleep, .sleepFailed:
      recheckSleepHistoryIfRequested()
    case .snapshot, .measurement, .synchronized, .sleepNeedsAuthorization:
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
