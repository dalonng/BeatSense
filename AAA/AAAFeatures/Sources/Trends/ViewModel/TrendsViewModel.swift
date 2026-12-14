import AACUseCases
import AANModels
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
  }

  private(set) var phase = Phase.loading
  private(set) var loadID: UUID?
  private(set) var isLoading = true

  @ObservationIgnored private var synchronized: Set<TodayHealthMetric> = []
  private let refreshHealthTrends = RefreshHealthTrends()

  /// Publish one local read after all metrics settle. Sleep can finish independently.
  func apply(_ update: RefreshHealthHistory.Update) {
    switch update {
    case .readingMeasurements:
      loadID = nil
      isLoading = true
      synchronized = []
    case let .synchronized(metrics):
      synchronized = metrics
      loadID = UUID()
    case .needsAuthorization: reset(to: .needsConnection)
    case .unavailable: reset(to: .unavailable)
    case .restricted: reset(to: .restricted)
    case .failed: reset(to: .failed)
    case .snapshot, .measurement, .sleepNeedsAuthorization, .sleep, .sleepFailed: break
    }
  }

  func hideReadings() {
    reset(to: .loading)
    isLoading = true
  }

  func load(id: UUID) async {
    guard id == loadID, !Task.isCancelled else {
      return
    }
    let result: Phase
    do {
      result = try await .ready(refreshHealthTrends(synchronized: synchronized))
    } catch {
      result = .failed
    }
    guard id == loadID, !Task.isCancelled else {
      return
    }
    reset(to: result)
  }

  private func reset(to phase: Phase) {
    self.phase = phase
    loadID = nil
    isLoading = false
    synchronized = []
  }
}
