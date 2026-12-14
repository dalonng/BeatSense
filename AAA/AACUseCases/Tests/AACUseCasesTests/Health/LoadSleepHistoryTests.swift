import AACUseCases
import AAJServices
@testable import AAMStorages
import Dependencies
import Foundation
import Testing

struct LoadSleepHistoryTests {
  @Test func `a local store error propagates from the launch task`() async throws {
    let file = URL.temporaryDirectory.appending(path: UUID().uuidString)
    try Data().write(to: file)
    defer { #expect(throws: Never.self) { try FileManager.default.removeItem(at: file) } }

    await #expect(throws: CocoaError.self) {
      try await withDependencies {
        $0.sleepSummaryRepository = SleepSummaryRepository(store: SleepSummaryStore(storage: .init(directory: file)))
      } operation: {
        try await LoadSleepHistory().run()
      }
    }
  }
}
