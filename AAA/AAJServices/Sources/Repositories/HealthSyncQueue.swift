import AANModels
import Foundation
import Synchronization

/// Windows share an in-flight import for the same type and local day. A different window
/// of dates must wait for the last transaction before reading the persisted anchor.
actor HealthSyncQueue<Value: Sendable> {
  private final class Import: Sendable {
    let day: Date
    let calendar: Calendar
    let sleepRevision: UUID?
    let task: Task<Value, any Error>
    private let consumers = Mutex(1)

    init(day: Date, calendar: Calendar, sleepRevision: UUID?, task: Task<Value, any Error>) {
      self.day = day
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

  private var imports: [HealthChange: Import] = [:]

  func run(
    _ type: HealthChange, at date: Date, calendar: Calendar, sleepRevision: UUID? = nil,
    operation: @escaping @Sendable () async throws -> Value
  ) async throws -> Value {
    try Task.checkCancellation()
    let day = calendar.startOfDay(for: date)
    let current: Import
    if let active = imports[type], active.day == day, active.calendar == calendar,
       active.sleepRevision == sleepRevision, active.join()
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
      current = Import(day: day, calendar: calendar, sleepRevision: sleepRevision, task: task)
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
