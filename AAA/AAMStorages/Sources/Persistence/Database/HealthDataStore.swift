import AARFoundation
import Foundation
import SwiftData

/// Lazily opens one protected database shared by all domain stores.
actor HealthDataStore {
  static let shared = HealthDataStore()
  private static let logger = AppLogging.logger(category: "TodayPerformance")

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
    let start = ContinuousClock.now
    let container = try ProtectedModelContainer.make(
      schema: Schema(versionedSchema: HealthDataSchemaV6.self),
      migrationPlan: HealthDataMigrationPlan.self,
      directory: directory,
      filename: "SleepSummaries.store"
    )
    let opened = ContinuousClock.now
    try HealthDataMigrationPlan.removeRetiredPreview(from: container)
    let end = ContinuousClock.now
    let containerMs = start.duration(to: opened).logMilliseconds
    let cleanupMs = opened.duration(to: end).logMilliseconds
    let totalMs = start.duration(to: end).logMilliseconds
    Self.logger.info("HealthDatabase open containerMs=\(containerMs) cleanupMs=\(cleanupMs) totalMs=\(totalMs)")
    let database = HealthDatabase(modelContainer: container)
    self.database = database
    return database
  }
}
