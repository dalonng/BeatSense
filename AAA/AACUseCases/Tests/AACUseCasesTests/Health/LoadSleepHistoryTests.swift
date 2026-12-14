import AACUseCases
import AAJServices
@testable import AAMStorages
import AANModels
import Dependencies
import Foundation
import Testing

struct LoadSleepHistoryTests {
  @Test func `a fresh launch skips the import when thirty wake days are already on disk`() async throws {
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { #expect(throws: Never.self) { try FileManager.default.removeItem(at: directory) } }

    let first = try Date("2020-01-01T08:00:00Z", strategy: .iso8601)
    let nights = (0 ..< 30).map { day in
      let wake = first.addingTimeInterval(Double(day) * 86400)
      return SleepSummary(startDate: wake.addingTimeInterval(-3600), endDate: wake, stageDurations: [.asleep: 3600])
    }
    let last = try #require(nights.last)
    try await SleepSummaryStore(storage: .init(directory: directory)).replace(
      nights,
      from: first,
      through: last.endDate,
      timeZone: .gmt
    )

    let shouldRun = try await withDependencies {
      $0.sleepSummaryRepository = SleepSummaryRepository(store: SleepSummaryStore(storage: .init(directory: directory)))
    } operation: {
      try await LoadSleepHistory().shouldRun()
    }
    #expect(!shouldRun)
  }

  @Test func `a local store error propagates from the launch condition`() async throws {
    let file = URL.temporaryDirectory.appending(path: UUID().uuidString)
    try Data().write(to: file)
    defer { #expect(throws: Never.self) { try FileManager.default.removeItem(at: file) } }

    await #expect(throws: CocoaError.self) {
      try await withDependencies {
        $0.sleepSummaryRepository = SleepSummaryRepository(store: SleepSummaryStore(storage: .init(directory: file)))
      } operation: {
        try await LoadSleepHistory().shouldRun()
      }
    }
  }
}
