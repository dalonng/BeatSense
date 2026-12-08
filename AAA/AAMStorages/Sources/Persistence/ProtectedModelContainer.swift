import Foundation
import SwiftData

enum ProtectedModelContainer {
  static func make(
    schema: Schema,
    migrationPlan: any SchemaMigrationPlan.Type,
    directory: URL,
    filename: String
  ) throws -> ModelContainer {
    var directory = directory
    try FileManager.default.createDirectory(
      at: directory,
      withIntermediateDirectories: true,
      attributes: [.protectionKey: FileProtectionType.complete]
    )
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try directory.setResourceValues(values)

    let configuration = ModelConfiguration(
      schema: schema,
      url: directory.appending(path: filename),
      cloudKitDatabase: .none
    )
    return try ModelContainer(for: schema, migrationPlan: migrationPlan, configurations: configuration)
  }
}
