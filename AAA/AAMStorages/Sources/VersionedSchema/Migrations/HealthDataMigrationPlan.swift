import SwiftData

enum HealthDataMigrationPlan: SchemaMigrationPlan {
  static let schemas: [any VersionedSchema.Type] = [
    HealthDataSchemaV1.self,
    HealthDataSchemaV2.self,
    HealthDataSchemaV3.self,
    HealthDataSchemaV4.self,
    HealthDataSchemaV5.self,
    HealthDataSchemaV6.self,
    HealthDataSchemaV7.self,
  ]
  static let stages: [MigrationStage] = [
    .lightweight(fromVersion: HealthDataSchemaV1.self, toVersion: HealthDataSchemaV2.self),
    .lightweight(fromVersion: HealthDataSchemaV2.self, toVersion: HealthDataSchemaV3.self),
    .lightweight(fromVersion: HealthDataSchemaV3.self, toVersion: HealthDataSchemaV4.self),
    .lightweight(fromVersion: HealthDataSchemaV4.self, toVersion: HealthDataSchemaV5.self),
    .lightweight(fromVersion: HealthDataSchemaV5.self, toVersion: HealthDataSchemaV6.self),
    .lightweight(fromVersion: HealthDataSchemaV6.self, toVersion: HealthDataSchemaV7.self),
  ]

  static func removeRetiredPreview(from container: ModelContainer) throws {
    // V5 is already installed. Dropping its only new table would repeat V4's migration checksum.
    // Remove the retired preview only when history opens, never on the preview's read path.
    let context = ModelContext(container)
    if try context.fetchCount(FetchDescriptor<HealthDataSchemaV5.TodaySnapshot>()) > 0 {
      try context.delete(model: HealthDataSchemaV5.TodaySnapshot.self)
      try context.save()
    }
  }
}
