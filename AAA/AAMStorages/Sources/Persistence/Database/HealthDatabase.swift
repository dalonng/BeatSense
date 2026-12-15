import SwiftData

@ModelActor
actor HealthDatabase {
  /// Synchronous operations keep the context and its managed rows on this actor.
  func read<Value: Sendable>(_ query: @Sendable (ModelContext) throws -> Value) rethrows -> Value {
    try query(modelContext)
  }

  @discardableResult
  func commit<Value: Sendable>(_ changes: @Sendable (ModelContext) throws -> Value) throws -> Value {
    do {
      let value = try changes(modelContext)
      try modelContext.save()
      return value
    } catch {
      modelContext.rollback()
      throw error
    }
  }
}
