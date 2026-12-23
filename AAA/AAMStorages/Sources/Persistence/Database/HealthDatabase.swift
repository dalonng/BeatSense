import Foundation
import SwiftData

@ModelActor
actor HealthDatabase {
  /// Synchronous operations keep the context and its managed rows on this actor.
  func read<Value: Sendable>(_ query: @Sendable (ModelContext) throws -> Value) rethrows -> Value {
    try query(modelContext)
  }

  @discardableResult
  func commit<Value: Sendable>(
    trace: MeasurementSyncTrace? = nil,
    queuedAt: ContinuousClock.Instant? = nil,
    _ changes: @Sendable (ModelContext) throws -> Value
  ) throws -> Value {
    let entered = trace?.now()
    if let entered {
      trace?.finish(.databaseWait, since: queuedAt, until: entered)
    }
    defer { trace?.finish(.databaseExecution, since: entered) }
    do {
      let value = try changes(modelContext)
      let saving = trace?.now()
      defer { trace?.finish(.save, since: saving) }
      try modelContext.save()
      return value
    } catch {
      modelContext.rollback()
      throw error
    }
  }
}
