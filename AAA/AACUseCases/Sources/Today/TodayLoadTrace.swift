import AAJServices
import AANModels
import Foundation
import Synchronization

/// Each foreground task owns a separate trace, inherited by its parallel queries and synchronous projections.
/// The app only installs a trace when a window has a diagnostics consumer.
public final class TodayLoadTrace: Sendable {
  public typealias Timing = (name: String, elapsed: Duration)

  public struct Section: Sendable {
    public let name: String
    public let status: String?
    public let timings: [Timing]
    public let database: Database?
  }

  public struct Database: Sendable {
    public let timings: [Timing]
    public let wait: Duration
    public let execution: Duration
    public let pages: Int
    public let deltaCount: Int
    public let fetchedCount: Int
    public let mergedCount: Int
    private let fullWindow: Bool
    public let reconciled: Bool
    public let skippedSort: Bool

    public var waitRatio: Double? {
      let total = wait + execution
      return total > .zero ? wait / total : nil
    }

    public var amplification: Double? {
      guard reconciled, !fullWindow, deltaCount > 0 else {
        return nil
      }
      return Double(mergedCount) / Double(deltaCount)
    }

    init(_ snapshot: HealthMeasurementRepository.ImportTrace.Snapshot) {
      timings = HealthMeasurementRepository.ImportTrace.Phase.allCases.compactMap { phase -> Timing? in
        snapshot.durations[phase].map { (phase.rawValue, $0) }
      }
      wait = snapshot.durations[.databaseWait] ?? .zero
      execution = snapshot.durations[.databaseExecution] ?? .zero
      pages = snapshot.pages
      deltaCount = snapshot.deltaCount
      fetchedCount = snapshot.fetchedCount
      mergedCount = snapshot.mergedCount
      fullWindow = snapshot.fullWindow
      reconciled = snapshot.durations[.reconciliation] != nil
      skippedSort = snapshot.skippedSort
    }
  }

  @TaskLocal public static var current: TodayLoadTrace?
  @TaskLocal static var baselineStep: Step = .baseline

  enum Scope: Hashable {
    case refresh, snapshot, sleep
    case measurement(TodayHealthMetric)

    var name: String {
      switch self {
      case .refresh: "RefreshHealthHistory"
      case .snapshot: "TodaySnapshotRepository"
      case .sleep: "Sleep"
      case let .measurement(metric): metric.rawValue
      }
    }
  }

  public enum Step: String, CaseIterable, Sendable {
    case refresh = "RefreshHealthHistory"
    case snapshotRead, snapshotWrite
    case sleep = "ReadTodaySleep"
    case sleepSync = "SynchronizeSleepHistory"
    case elapsed, sync = "SynchronizeMeasurementHistory"
    case acquire, cursor, healthKit = "HealthKit", commit
    case dailyTrend = "ReadDailyHealthTrend"
    case trendReading = "ReadTodayHealth (trend)"
    case trendBaseline = "CalculateTodayPersonalBaseline (trend)"
    case read = "SwiftData"
    case project = "ReadTodayHealth"
    case baseline = "CalculateTodayPersonalBaseline"
  }

  private struct Measurements {
    var durations: [Step: Duration] = [:]
    var status: String?
    var database: Database?
  }

  private let measurements = Mutex<[Scope: Measurements]>([:])

  public init() {}

  func record(_ scope: Scope, _ step: Step, _ duration: Duration, status: String? = nil) {
    measurements.withLock { values in
      values[scope, default: Measurements()].durations[step, default: .zero] += duration
      if let status {
        values[scope]?.status = status
      }
    }
  }

  func recordDatabase(_ scope: Scope, _ snapshot: HealthMeasurementRepository.ImportTrace.Snapshot) {
    // Joined imports have no local commits. Do not attribute another window’s work to this trace.
    guard snapshot.pages > 0 else {
      return
    }
    let database = Database(snapshot)
    measurements.withLock { $0[scope, default: Measurements()].database = database }
  }

  /// Optional chaining at the call site skips the clock read when no trace is installed.
  struct Interval {
    let trace: TodayLoadTrace
    let scope: Scope
    let step: Step
    private let start = ContinuousClock.now

    func finish(status: String? = nil) {
      trace.record(scope, step, start.duration(to: .now), status: status)
    }
  }

  func start(_ scope: Scope, _ step: Step) -> Interval {
    Interval(trace: self, scope: scope, step: step)
  }

  public var sections: [Section] {
    let values = measurements.withLock { $0 }
    let scopes: [Scope] = [.refresh, .snapshot, .sleep] + TodayHealthMetric.allCases.map(Scope.measurement)
    return scopes.compactMap { scope -> Section? in
      guard let value = values[scope] else {
        return nil
      }
      let timings = Step.allCases.compactMap { step in
        value.durations[step].map { (step.rawValue, $0) }
      }
      return .init(name: scope.name, status: value.status, timings: timings, database: value.database)
    }
  }
}
