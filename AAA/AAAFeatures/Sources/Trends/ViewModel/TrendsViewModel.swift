import AACUseCases
import AANModels
import Foundation
import Observation

@MainActor
@Observable
final class TrendsViewModel {
  enum Phase: Equatable {
    case loading
    case needsConnection
    case unavailable
    case restricted
    case ready(RefreshHealthTrends.Snapshot)
    case failed
  }

  private(set) var phase = Phase.loading
  private(set) var sleepHeartRate = SleepHeartRate.loading
  private(set) var loadID: UUID?
  private(set) var isLoading = true

  private(set) var synchronized: Set<TodayHealthMetric> = []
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
    case let .sleepHeartRate(result):
      if sleepHeartRate != result {
        sleepHeartRate = result
      }
    case .needsAuthorization: reset(to: .needsConnection)
    case .unavailable: reset(to: .unavailable)
    case .restricted: reset(to: .restricted)
    case .failed: reset(to: .failed)
    case .snapshot, .measurement, .sleepNeedsAuthorization, .sleep, .sleepFailed: break
    }
  }

  func calendarDidChange() {
    // Never render newly regrouped wake dates on an axis from the previous time zone.
    reset(to: .loading)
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
    phase = result
    loadID = nil
    isLoading = false
  }

  /// Only a failed SwiftData read can be retried. HealthKit updates arrive through the coordinator.
  func retryRead() {
    guard !isLoading, case let .ready(snapshot) = phase,
          synchronized.contains(where: { snapshot.series[$0] == .failed })
    else {
      return
    }
    isLoading = true
    loadID = UUID()
  }

  private func reset(to phase: Phase) {
    if self.phase != phase {
      self.phase = phase
    }
    loadID = nil
    sleepHeartRate = .loading
    isLoading = phase == .loading
    synchronized = []
  }
}
