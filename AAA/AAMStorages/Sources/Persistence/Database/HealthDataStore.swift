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
    let containerMs = String(format: "%.2f", start.duration(to: opened) / .milliseconds(1))
    let cleanupMs = String(format: "%.2f", opened.duration(to: end) / .milliseconds(1))
    let totalMs = String(format: "%.2f", start.duration(to: end) / .milliseconds(1))
    Self.logger.info("HealthDatabase open containerMs=\(containerMs) cleanupMs=\(cleanupMs) totalMs=\(totalMs)")
    let database = HealthDatabase(modelContainer: container)
    self.database = database
    return database
  }
}
