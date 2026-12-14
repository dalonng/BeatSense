import SwiftData

enum HealthDataMigrationPlan: SchemaMigrationPlan {
  static let schemas: [any VersionedSchema.Type] = [
    HealthDataSchemaV1.self,
    HealthDataSchemaV2.self,
    HealthDataSchemaV3.self,
    HealthDataSchemaV4.self,
  ]
  static let stages: [MigrationStage] = [
    .lightweight(fromVersion: HealthDataSchemaV1.self, toVersion: HealthDataSchemaV2.self),
    .lightweight(fromVersion: HealthDataSchemaV2.self, toVersion: HealthDataSchemaV3.self),
    .lightweight(fromVersion: HealthDataSchemaV3.self, toVersion: HealthDataSchemaV4.self),
  ]
}
