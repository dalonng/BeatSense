import AACUseCases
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
  @ObservationIgnored private var pendingRequest = RefreshHealthHistory.Request.automatic
  @ObservationIgnored private var pendingHealthRefresh = false

  private let refreshHealthHistory = RefreshHealthHistory()
  private let launchManager: LaunchManager

  init(launchManager: LaunchManager) {
    self.launchManager = launchManager
  }

  func revalidate() {
    discardPendingHealthRefresh()
    isLoading = true
    loadID = UUID()
  }

  func suspend() {
    activeLoadToken = nil
    isLoading = false
    canObserveHealthChanges = false
    discardPendingHealthRefresh()
    if case .connect = pendingRequest {
      pendingRequest = .automatic
    }
  }

  func receiveHealthChange() {
    guard canObserveHealthChanges, !Task.isCancelled else {
      return
    }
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
    if activeLoadToken != nil {
      pendingHealthRefresh = true
    } else {
      reload(.automatic)
    }
  }

  func discardPendingHealthRefresh() {
    healthChangeID = nil
    pendingHealthRefresh = false
  }

  func load(id: UUID, onUpdate: @MainActor (RefreshHealthHistory.Update) -> Void) async {
    guard id == loadID, !Task.isCancelled else {
      return
    }
    let token = UUID()
    activeLoadToken = token
    pendingHealthRefresh = false
    defer { finishLoad(id: id, token: token) }

    let request = pendingRequest
    // Activation after the permission sheet can supersede this read. Carry the user's
    // backfill request into that refresh without presenting the permission sheet again.
    if case .connect = pendingRequest {
      pendingRequest = .refresh
    }
    isLoading = true

    await refreshHealthHistory(
      request,
      isCurrent: { id == loadID && token == activeLoadToken },
      onUpdate: { update in
        apply(update)
        onUpdate(update)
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
    case .measurement, .synchronized, .sleepNeedsAuthorization:
      break
    }
  }

  private func recheckSleepHistoryIfRequested() {
    guard pendingRequest == .refresh else {
      return
    }
    pendingRequest = .automatic
    launchManager.recheck(LoadSleepHistory.self)
  }

  func reload(_ request: RefreshHealthHistory.Request) {
    guard !isLoading else {
      return
    }
    pendingRequest = request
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
    guard pendingHealthRefresh else {
      return
    }
    pendingHealthRefresh = false
    if healthChangeID == nil, canObserveHealthChanges, !Task.isCancelled {
      reload(.automatic)
    }
  }
}
