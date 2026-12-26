import AACUseCases
import AANModels
import Foundation
import Observation

@MainActor
@Observable
final class TrendsViewModel {
  enum Phase: Equatable {
    case loading
    case ready(RefreshHealthTrends.Snapshot)
    case failed
  }

  enum Read: Equatable {
    case preview(UUID)
    case verified(UUID)
  }

  private(set) var phase = Phase.loading
  private(set) var sleepDuration: RefreshHealthTrends.Series?
  private(set) var sleepHeartRate = SleepHeartRate.loading
  private(set) var loadID: UUID?
  private(set) var isLoading = true

  /// Local reads and retries must use the same calendar window as the committed projection.
  private var projection: (metrics: Set<TodayHealthMetric>, context: HealthDateContext)?
  private let clock: AppClock
  private let refreshHealthTrends = RefreshHealthTrends()

  init(clock: AppClock) {
    self.clock = clock
  }

  var synchronized: Set<TodayHealthMetric> {
    projection?.metrics ?? []
  }

  /// The window starts the local preview before the first tab visit. A committed projection takes priority.
  var pendingRead: Read? {
    if let loadID {
      return .verified(loadID)
    }
    return phase == .loading ? .preview(clock.revision) : nil
  }

  func loadPreview(revision: UUID) async {
    let context = clock.captureContext()
    guard !Task.isCancelled, pendingRead == .preview(revision),
          let preview = await refreshHealthTrends.preview(context: context)
    else {
      return
    }
    clock.reconcile()
    applyPreview(preview.snapshot, sleep: preview.sleepDuration, revision: revision)
  }

  func applyPreview(_ snapshot: RefreshHealthTrends.Snapshot, sleep: RefreshHealthTrends.Series?, revision: UUID) {
    guard !Task.isCancelled, pendingRead == .preview(revision) else {
      return
    }
    // Live sleep (including an empty result or a read failure) may arrive before the measurement sync.
    if sleepDuration == nil {
      sleepDuration = sleep
    }
    phase = .ready(snapshot)
  }

  /// Publish one local read after all metrics settle. Sleep can finish independently.
  func apply(_ update: RefreshHealthHistory.Update) {
    switch update {
    case .readingMeasurements:
      loadID = nil
      isLoading = true
      projection = nil
    case let .synchronized(metrics, context):
      projection = (metrics, context)
      loadID = UUID()
    case let .sleep(_, durations):
      sleepDuration = .readings(durations)
    case .sleepFailed:
      sleepDuration = .failed
    case let .sleepHeartRate(result):
      if sleepHeartRate != result {
        sleepHeartRate = result
      }
    case .failed: reset(to: .failed)
    case .snapshot, .measurement: break
    }
  }

  func calendarDidChange() {
    // Never render newly regrouped wake dates on an axis from the previous time zone.
    reset(to: .loading)
  }

  func load(id: UUID) async {
    clock.reconcile()
    guard id == loadID, let projection, !Task.isCancelled else {
      return
    }
    let result: Phase
    do {
      result = try await .ready(refreshHealthTrends(synchronized: projection.metrics, context: projection.context))
    } catch {
      result = .failed
    }
    clock.reconcile()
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
    sleepDuration = nil
    sleepHeartRate = .loading
    isLoading = phase == .loading
    projection = nil
  }
}
