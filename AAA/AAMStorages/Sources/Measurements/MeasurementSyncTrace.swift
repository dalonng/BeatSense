import AANModels
import Foundation
import Synchronization

/// One foreground import, including all its pages. Never retains samples or identifiers.
public final class MeasurementSyncTrace: Sendable {
  public enum Phase: String, Sendable, CaseIterable {
    case databaseWait
    case databaseExecution
    case decode
    case reconciliation
    case fetch
    case sort
    case save
  }

  public struct Snapshot: Equatable, Sendable {
    public private(set) var durations: [Phase: Duration] = [:]
    public private(set) var pages = 0
    public private(set) var deltaCount = 0
    public private(set) var fetchedCount = 0
    public private(set) var mergedCount = 0
    public private(set) var fullWindow = false
    public private(set) var skippedSort = false
  }

  private let state = Mutex(Snapshot())

  public init() {}

  public var snapshot: Snapshot {
    state.withLock { $0 }
  }
}

extension MeasurementSyncTrace {
  func page() {
    state.withLock { $0.recordPage() }
  }

  func input(_ changes: HealthMeasurementChanges) {
    state.withLock { $0.recordInput(changes) }
  }

  func fetched(_ count: Int) {
    state.withLock { $0.recordFetch(count) }
  }

  func projected(_ count: Int, skippedSort: Bool) {
    state.withLock { $0.recordProjection(count, skippedSort: skippedSort) }
  }

  func now() -> ContinuousClock.Instant {
    .now
  }

  func finish(_ phase: Phase, since start: ContinuousClock.Instant?, until end: ContinuousClock.Instant = .now) {
    guard let start else {
      return
    }
    let elapsed = start.duration(to: end)
    state.withLock { $0.add(elapsed, to: phase) }
  }
}

private extension MeasurementSyncTrace.Snapshot {
  mutating func recordPage() {
    pages += 1
  }

  /// Count the reconciled input once, including previously staged pages after a restart.
  mutating func recordInput(_ changes: HealthMeasurementChanges) {
    deltaCount = changes.measurements.count
    if case .fullWindow = changes.scope {
      fullWindow = true
    }
  }

  mutating func recordFetch(_ count: Int) {
    fetchedCount += count
  }

  mutating func recordProjection(_ count: Int, skippedSort: Bool) {
    mergedCount += count
    self.skippedSort = skippedSort
  }

  mutating func add(_ elapsed: Duration, to phase: MeasurementSyncTrace.Phase) {
    durations[phase, default: .zero] += elapsed
  }
}
