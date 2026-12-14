import SwiftData

@ModelActor
actor HealthDatabase {
  /// Synchronous operations keep the context and its managed rows on this actor.
  func read<Value: Sendable>(_ query: @Sendable (ModelContext) throws -> Value) rethrows -> Value {
    try query(modelContext)
  }

  func commit(_ changes: @Sendable (ModelContext) throws -> Void) throws {
    do {
      try changes(modelContext)
      try modelContext.save()
    } catch {
      modelContext.rollback()
      throw error
    }
  }
}
