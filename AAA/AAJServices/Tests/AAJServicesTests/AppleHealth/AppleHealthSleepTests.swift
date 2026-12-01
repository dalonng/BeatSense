import AAJServices
import Foundation
import Testing

struct AppleHealthSleepTests {
  private let empty = DateInterval(start: Date(timeIntervalSinceReferenceDate: 100), duration: 0)

  @Test func `empty windows are rejected before querying the store`() async {
    await #expect(throws: AppleHealthError.queryFailed) {
      try await AppleHealthClient().sleepSamples(in: empty)
    }
  }

  @Test func `a pre-cancelled sleep read throws cancellation before validating the window`() async {
    await withTaskGroup(of: Void.self) { group in
      group.cancelAll()
      group.addTask {
        await #expect(throws: CancellationError.self) {
          try await AppleHealthClient().sleepSamples(in: empty)
        }
      }
    }
  }
}
