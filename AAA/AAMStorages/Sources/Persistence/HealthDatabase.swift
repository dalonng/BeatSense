import SwiftData

@ModelActor
actor HealthDatabase {
  func commit(_ changes: () throws -> Void) throws {
    do {
      try changes()
      try modelContext.save()
    } catch {
      modelContext.rollback()
      throw error
    }
  }
}
