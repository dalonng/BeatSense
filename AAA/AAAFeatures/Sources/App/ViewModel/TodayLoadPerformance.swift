import AACUseCases
import AARFoundation
import Foundation
#if AABDEVELOP
  import AABDevelop
#endif

/// One foreground read, including the time spent delivering results to the window's models.
struct TodayLoadPerformance {
  enum Trigger: String {
    case initial, revalidation, healthChange, connect
  }

  private static let logger = AppLogging.logger(category: "TodayPerformance")
  private let start = ContinuousClock.now
  private let id: UUID
  private let trigger: Trigger
  private var milestones: [(name: String, elapsed: Duration)] = []
  private var firstResult: Duration?
  private var lastResult: Duration?
  private var failed = false

  init(id: UUID, trigger: Trigger) {
    self.id = id
    self.trigger = trigger
    Self.logger.info("TodayLoad begin id=\(id) trigger=\(trigger.rawValue)")
  }

  mutating func record(_ update: RefreshHealthHistory.Update) {
    let elapsed = start.duration(to: .now)
    let name: String
    switch update {
    case .snapshot:
      milestones.append(("snapshot", elapsed))
      return
    case .readingMeasurements:
      milestones.append(("ready", elapsed))
      return
    case .synchronized, .needsAuthorization, .unavailable, .restricted:
      return
    case .failed:
      failed = true
      return
    case .sleep, .sleepNeedsAuthorization:
      name = "sleep"
    case .sleepFailed:
      name = "sleep"
      failed = true
    case let .sleepHeartRate(result):
      name = "sleepHeartRate"
      if result == .failed {
        failed = true
      }
    case let .measurement(metric, reading):
      name = metric.rawValue
      if case .failed = reading {
        failed = true
      }
    }
    firstResult = firstResult ?? elapsed
    lastResult = elapsed
    milestones.append((name, elapsed))
  }

  struct Summary {
    let id: UUID
    let trigger: String
    let outcome: String
    let total: Duration
    let milestones: [(name: String, elapsed: Duration)]

    var logMessage: String {
      let fields = milestones.map { "\($0.name)Ms=\(Int($0.elapsed.millisecondsValue))" }.joined(separator: " ")
      return "id=\(id) trigger=\(trigger) outcome=\(outcome) \(fields) totalMs=\(Int(total.millisecondsValue))"
    }
  }

  func report(windowStart: ContinuousClock.Instant, isCurrent: Bool) -> Summary {
    let end = ContinuousClock.now
    var timings = milestones
    if let snapshot = milestones.first(where: { $0.name == "snapshot" }) {
      timings.append(("snapshotWindow", windowStart.duration(to: start) + snapshot.elapsed))
    }
    if let firstResult, let lastResult {
      timings.append(("firstResult", firstResult))
      timings.append(("spread", lastResult - firstResult))
    }
    timings.append(("window", windowStart.duration(to: end)))
    return Summary(
      id: id, trigger: trigger.rawValue, outcome: outcome(isCurrent: isCurrent),
      total: start.duration(to: end), milestones: timings
    )
  }

  private func outcome(isCurrent: Bool) -> String {
    guard !Task.isCancelled else {
      return "cancelled"
    }
    guard isCurrent else {
      return "superseded"
    }
    guard firstResult != nil else {
      return failed ? "failed" : "stopped"
    }
    return failed ? "partialFailure" : "completed"
  }
}

extension TodayLoadPerformance {
  /// Starts with the window so a refresh that precedes TodayScreen is included.
  @MainActor
  struct Window {
    private let start = ContinuousClock.now
    #if AABDEVELOP
      let history = TodayLoadHistory()
    #endif

    func measure(
      id: UUID, trigger: Trigger, isCurrent: () -> Bool,
      _ operation: @MainActor (inout TodayLoadPerformance) async -> Void
    ) async {
      var attempt = TodayLoadPerformance(id: id, trigger: trigger)
      #if AABDEVELOP
        let startedAt = Date.now
        let trace = TodayLoadTrace()
        await TodayLoadTrace.$current.withValue(trace) { await operation(&attempt) }
      #else
        await operation(&attempt)
      #endif
      let summary = attempt.report(windowStart: start, isCurrent: isCurrent())
      logger.info("TodayLoad end \(summary.logMessage)")
      #if AABDEVELOP
        history.record(
          attempt: (id, startedAt), result: (trigger.rawValue, summary.outcome),
          total: summary.total, milestones: summary.milestones, trace: trace
        )
      #endif
    }
  }
}
