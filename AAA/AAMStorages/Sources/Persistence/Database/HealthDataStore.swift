import Foundation
import SwiftData

/// Lazily opens one protected database shared by all domain stores.
actor HealthDataStore {
  static let shared = HealthDataStore()

  private let directory: URL
  private var database: HealthDatabase?

  private init() {
    // V1 installations already store their sleep data at this location.
    self.init(directory: URL.applicationSupportDirectory.appending(path: "SleepSummaries", directoryHint: .isDirectory))
  }

  init(directory: URL) {
    self.directory = directory
  }

  func open() throws -> HealthDatabase {
    if let database {
      return database
    }
    let container = try ProtectedModelContainer.make(
      schema: Schema(versionedSchema: HealthDataSchemaV6.self),
      migrationPlan: HealthDataMigrationPlan.self,
      directory: directory,
      filename: "SleepSummaries.store"
    )
    try HealthDataMigrationPlan.removeRetiredPreview(from: container)
    let database = HealthDatabase(modelContainer: container)
    self.database = database
    return database
  }
}
