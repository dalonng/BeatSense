import AAJServices
import AAKHealthKit
@testable import AAMStorages
import Foundation
import Testing

struct SleepSummaryRepositoryTests {
  @Test func `cancelled startup and Today reads propagate cancellation before opening the store`() async {
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
    let repository = SleepSummaryRepository(sleepStore: SleepSummaryStore(directory: directory))
    await withTaskGroup(of: Void.self) { group in
      group.cancelAll()
      group.addTask {
        await #expect(throws: CancellationError.self) {
          try await repository.last30Days()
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
    let repository = SleepSummaryRepository(sleepStore: SleepSummaryStore(directory: directory))
    let invalidDate = Date(timeIntervalSinceReferenceDate: .infinity)
    await #expect(throws: AppleHealthError.queryFailed) {
      try await repository.last30Days(now: invalidDate)
    }
    await #expect(throws: AppleHealthError.queryFailed) {
      try await repository.today(now: invalidDate)
    }
    #expect(!FileManager.default.fileExists(atPath: directory.path()))
  }
}
