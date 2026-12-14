import AAJServices
import AAKHealthKit
@testable import AAMStorages
import AANModels
import Foundation
import Testing

struct SleepSummaryRepositoryTests {
  @Test func `thirty saved wake days can be old and nonconsecutive`() async throws {
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { #expect(throws: Never.self) { try FileManager.default.removeItem(at: directory) } }
    let nights = (0 ..< 31).map { index in
      let wake = Date(timeIntervalSinceReferenceDate: Double(index * 2 * 86400 + 8 * 3600))
      return SleepSummary(startDate: wake.addingTimeInterval(-3600), endDate: wake, stageDurations: [.asleep: 3600])
    }

    do {
      let store = SleepSummaryStore(storage: .init(directory: directory))
      let repository = SleepSummaryRepository(store: store)
      #expect(try await !repository.hasThirtyDaysOfSleepHistory())
      try await store.replace(
        Array(nights.prefix(29)), from: nights[0].endDate, through: nights[28].endDate, timeZone: .gmt
      )
      #expect(try await !repository.hasThirtyDaysOfSleepHistory())
      try await store.save(nights[0], timeZone: .gmt)
      #expect(try await !repository.hasThirtyDaysOfSleepHistory())
      try await store.save(nights[29], timeZone: .gmt)
      #expect(try await repository.hasThirtyDaysOfSleepHistory())
      try await store.save(nights[30], timeZone: .gmt)
      #expect(try await repository.hasThirtyDaysOfSleepHistory())
    }

    let reopened = SleepSummaryStore(storage: .init(directory: directory))
    let repository = SleepSummaryRepository(store: reopened)
    #expect(try await repository.hasThirtyDaysOfSleepHistory())
    try await reopened.replace([], from: nights[29].endDate, through: nights[30].endDate, timeZone: .gmt)
    #expect(try await !repository.hasThirtyDaysOfSleepHistory())
  }

  @Test func `local history check propagates a failure to open storage`() async throws {
    let file = URL.temporaryDirectory.appending(path: UUID().uuidString)
    try Data().write(to: file)
    defer { #expect(throws: Never.self) { try FileManager.default.removeItem(at: file) } }
    let repository = SleepSummaryRepository(store: SleepSummaryStore(storage: .init(directory: file)))
    await #expect(throws: CocoaError.self) {
      try await repository.hasThirtyDaysOfSleepHistory()
    }
  }

  @Test func `cancelled startup and Today reads propagate cancellation before opening the store`() async {
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
    let repository = SleepSummaryRepository(store: SleepSummaryStore(storage: .init(directory: directory)))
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
    let repository = SleepSummaryRepository(store: SleepSummaryStore(storage: .init(directory: directory)))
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
