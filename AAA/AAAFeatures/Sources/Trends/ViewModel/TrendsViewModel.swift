import AACUseCases
import Foundation
import Observation

@MainActor
@Observable
final class TrendsViewModel {
  enum Phase {
    case loading
    case needsConnection
    case unavailable
    case restricted
    case ready(RefreshHealthTrends.Snapshot)
    case failed

    var rechecksAccessOnAppearance: Bool {
      if case .needsConnection = self {
        return true
      }
      return false
    }
  }

  private(set) var phase = Phase.loading
  // A completed load stays settled across tab switches. A cancelled load remains pending for the next appearance.
  private(set) var loadID: UUID? = UUID()
  var isLoading: Bool {
    loadID != nil
  }

  @ObservationIgnored private var activeLoadToken: UUID?
  @ObservationIgnored private var isConnecting = false
  @ObservationIgnored private var authorizationRequested = false
  @ObservationIgnored private var refreshAfterLoad = false

  private let refreshHealthTrends = RefreshHealthTrends()

  func connect() {
    guard case .needsConnection = phase, !isConnecting else {
      return
    }
    isConnecting = true
    authorizationRequested = true
    scheduleLoad(hidingReadings: true)
  }

  func reload() {
    guard !isConnecting else {
      return
    }
    if case .ready = phase {
      scheduleLoad(hidingReadings: false)
    } else {
      scheduleLoad(hidingReadings: true)
    }
  }

  func revalidate() {
    guard !isConnecting else {
      return
    }
    scheduleLoad(hidingReadings: true)
  }

  func receiveHealthChange() {
    if activeLoadToken != nil {
      // Finish the current read, then query once for all changes received while it ran.
      refreshAfterLoad = true
    } else if loadID == nil {
      scheduleLoad(hidingReadings: false)
    }
  }

  func hideReadings() {
    isConnecting = false
    authorizationRequested = false
    scheduleLoad(hidingReadings: true)
  }

  func cancelConnection() {
    if isConnecting {
      hideReadings()
    }
  }

  func load(id: UUID) async {
    guard id == loadID, !Task.isCancelled else {
      return
    }
    let token = UUID()
    let requestAuthorization = authorizationRequested
    activeLoadToken = token
    authorizationRequested = false
    refreshAfterLoad = false
    defer {
      if activeLoadToken == token {
        activeLoadToken = nil
        isConnecting = false
      }
    }

    let nextPhase: Phase
    do {
      let snapshot = try await refreshHealthTrends(requestAuthorization: requestAuthorization)
      nextPhase = .ready(snapshot)
    } catch RefreshHealthTrends.LoadError.needsAuthorization {
      nextPhase = .needsConnection
    } catch RefreshHealthTrends.LoadError.unavailable {
      nextPhase = .unavailable
    } catch RefreshHealthTrends.LoadError.restricted {
      nextPhase = .restricted
    } catch {
      nextPhase = .failed
    }
    guard id == loadID, activeLoadToken == token, !Task.isCancelled else {
      return
    }
    phase = nextPhase
    loadID = refreshAfterLoad ? UUID() : nil
  }

  private func scheduleLoad(hidingReadings: Bool) {
    activeLoadToken = nil
    if hidingReadings {
      phase = .loading
    }
    loadID = UUID()
  }
}
