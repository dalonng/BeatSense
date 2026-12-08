import Foundation
import Testing

/// Each Swift Testing suite instance owns its database directory for one test case.
final class TemporaryStoreDirectory: Sendable {
  let url = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)

  deinit {
    do {
      try FileManager.default.removeItem(at: url)
    } catch let error as CocoaError where error.code == .fileNoSuchFile || error.code == .fileReadNoSuchFile {
      // A store opens lazily, so some tests may finish before the directory is created.
    } catch {
      Issue.record(error)
    }
  }
}
