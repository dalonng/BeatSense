@testable import AAMStorages
import Foundation
import Testing

/// A suite instance owns this directory for one test case, including parameterized cases.
final class TemporaryHealthHistoryDirectory: Sendable {
  private let url = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)

  func makeStore() -> HealthHistoryStore {
    HealthHistoryStore(directory: url)
  }

  func makeSleepStore() -> SleepSummaryStore {
    SleepSummaryStore(directory: url)
  }

  deinit {
    do {
      try FileManager.default.removeItem(at: url)
    } catch let error as CocoaError where error.code == .fileNoSuchFile {
      // The store creates its directory lazily, on the first database operation.
    } catch {
      Issue.record(error)
    }
  }
}
