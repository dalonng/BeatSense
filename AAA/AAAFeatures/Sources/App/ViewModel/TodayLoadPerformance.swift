import AACUseCases
import AARFoundation
import Foundation

/// One foreground read, including the time spent delivering results to the window's models.
struct TodayLoadPerformance {
  enum Trigger: String {
    case initial, revalidation, healthChange, manual, connect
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

  func finish(windowStart: ContinuousClock.Instant, isCurrent: Bool) {
    Self.logger.info("TodayLoad end \(summary(windowStart: windowStart, isCurrent: isCurrent))")
  }

  func summary(windowStart: ContinuousClock.Instant, isCurrent: Bool) -> String {
    let end = ContinuousClock.now
    var timings = milestones
    if let snapshot = milestones.first(where: { $0.name == "snapshot" }) {
      timings.append(("snapshotWindow", windowStart.duration(to: start) + snapshot.elapsed))
    }
    if let firstResult, let lastResult {
      timings.append(("firstResult", firstResult))
      timings.append(("spread", lastResult - firstResult))
    }
    timings.append(("total", start.duration(to: end)))
    timings.append(("window", windowStart.duration(to: end)))
    let fields = timings.map { "\($0.name)Ms=\(Int($0.elapsed / .milliseconds(1)))" }.joined(separator: " ")
    return "id=\(id) trigger=\(trigger.rawValue) outcome=\(outcome(isCurrent: isCurrent)) \(fields)"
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
