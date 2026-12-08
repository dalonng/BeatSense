import Foundation
import SwiftData

/// Stores sleep summaries, heart rate and heart rate variability on this device.
public actor HealthDataStore {
  public enum StoreError: Error, Equatable {
    case invalidSummary
    case invalidWakeDate
    case invalidInterval
    case invalidMeasurement
    case unsupportedMetric
  }

  private let directory: URL
  private var database: HealthDatabase?

  public init() {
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
      schema: Schema(versionedSchema: HealthDataSchemaV2.self),
      migrationPlan: HealthDataMigrationPlan.self,
      directory: directory,
      filename: "SleepSummaries.store"
    )
    let database = HealthDatabase(modelContainer: container)
    self.database = database
    return database
  }
}
