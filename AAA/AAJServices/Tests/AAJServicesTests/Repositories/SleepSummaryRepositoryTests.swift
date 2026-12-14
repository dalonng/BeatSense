import AAJServices
import AAKHealthKit
@testable import AAMStorages
import AANModels
import Foundation
import Testing

struct SleepSummaryRepositoryTests {
  @Test func `synchronizing sleep propagates a failure to open storage`() async throws {
    let file = URL.temporaryDirectory.appending(path: UUID().uuidString)
    try Data().write(to: file)
    defer { #expect(throws: Never.self) { try FileManager.default.removeItem(at: file) } }
    let repository = SleepSummaryRepository(store: SleepSummaryStore(storage: .init(directory: file)))
    await #expect(throws: CocoaError.self) {
      try await repository.synchronizeHistory()
    }
  }

  @Test func `cancelled startup and Today reads propagate cancellation before opening the store`() async {
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
    let repository = SleepSummaryRepository(store: SleepSummaryStore(storage: .init(directory: directory)))
    await withTaskGroup(of: Void.self) { group in
      group.cancelAll()
      group.addTask {
        await #expect(throws: CancellationError.self) {
          try await repository.synchronizeHistory()
        }
        await #expect(throws: CancellationError.self) {
          try await repository.today()
        }
      }
    }
    #expect(!FileManager.default.fileExists(atPath: directory.path()))
  }

  @Test func `invalid dates cannot start a history query or change local summaries`() async {
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
    let repository = SleepSummaryRepository(store: SleepSummaryStore(storage: .init(directory: directory)))
    let invalidDate = Date(timeIntervalSinceReferenceDate: .infinity)
    await #expect(throws: AppleHealthError.queryFailed) {
      try await repository.synchronizeHistory(now: invalidDate)
    }
    await #expect(throws: AppleHealthError.queryFailed) {
      try await repository.today(now: invalidDate)
    }
    #expect(!FileManager.default.fileExists(atPath: directory.path()))
  }
}
