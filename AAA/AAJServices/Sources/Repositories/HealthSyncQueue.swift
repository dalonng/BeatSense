import AANModels
import Foundation
import Synchronization

/// Incompatible requests wait for the last commit before reading the persisted anchor.
actor HealthSyncQueue<Value: Sendable> {
  /// Longevity has separate six-month anchors, even for sources shared with Today and Trends.
  enum Source: Hashable, Sendable {
    case measurement(TodayHealthMetric)
    case sleep
    case longevity(LongevityDailyMetric)
    case longevitySleep
  }

  private final class Import: Sendable {
    let cutoff: Date
    let calendar: Calendar
    let sleepRevision: UUID?
    let task: Task<Value, any Error>
    private let consumers = Mutex(1)

    init(cutoff: Date, calendar: Calendar, sleepRevision: UUID?, task: Task<Value, any Error>) {
      self.cutoff = cutoff
      self.calendar = calendar
      self.sleepRevision = sleepRevision
      self.task = task
    }

    func join() -> Bool {
      consumers.withLock { count in
        guard count > 0 else {
          return false
        }
        count += 1
        return true
      }
    }

    func cancelConsumer() {
      let last = consumers.withLock { count in
        count -= 1
        return count == 0
      }
      if last {
        task.cancel()
      }
    }
  }

  private var imports: [Source: Import] = [:]

  func run(
    _ type: Source, at date: Date, calendar: Calendar, sleepRevision: UUID? = nil,
    operation: @escaping @Sendable () async throws -> Value
  ) async throws -> Value {
    try Task.checkCancellation()
    // Today can share earlier work from this day, but never a future cutoff after a clock rollback.
    // A Longevity notification may refer to samples after the first query, so its cutoff must match.
    let earliestCutoff = switch type {
    case .measurement, .sleep: calendar.startOfDay(for: date)
    case .longevity, .longevitySleep: date
    }
    let current: Import
    if let active = imports[type], active.calendar == calendar, active.sleepRevision == sleepRevision,
       earliestCutoff <= active.cutoff, active.cutoff <= date, active.join()
    {
      current = active
    } else {
      let previous = imports[type]?.task
      // A window may close while another still awaits this import. Only the last
      // cancelling consumer owns cancellation of the shared work.
      let task = Task {
        _ = await previous?.result
        try Task.checkCancellation()
        return try await operation()
      }
      current = Import(cutoff: date, calendar: calendar, sleepRevision: sleepRevision, task: task)
      imports[type] = current
    }
    let result = await withTaskCancellationHandler {
      await current.task.result
    } onCancel: {
      current.cancelConsumer()
    }
    if imports[type] === current {
      imports[type] = nil
    }
    try Task.checkCancellation()
    return try result.get()
  }
}
