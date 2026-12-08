import SwiftData

enum HealthDataMigrationPlan: SchemaMigrationPlan {
  static let schemas: [any VersionedSchema.Type] = [
    HealthDataSchemaV1.self,
    HealthDataSchemaV2.self,
  ]
  static let stages: [MigrationStage] = [
    .lightweight(fromVersion: HealthDataSchemaV1.self, toVersion: HealthDataSchemaV2.self),
  ]
}
