import AAKHealthKit
import Foundation
import Testing

struct AppleHealthSleepTests {
  private let empty = DateInterval(start: Date(timeIntervalSinceReferenceDate: 100), duration: 0)

  @Test func `empty windows are rejected before querying the store`() async {
    await #expect(throws: AppleHealthError.queryFailed) {
      try await AppleHealthClient().sleepSamples(in: empty)
    }
  }

  @Test func `a future first wake day is rejected before querying the store`() async {
    let now = Date(timeIntervalSinceReferenceDate: 0)
    let future = now.addingTimeInterval(3 * 24 * 3600)
    await #expect(throws: AppleHealthError.queryFailed) {
      try await AppleHealthClient().sleepSessions(wakingSince: future, now: now, calendar: .current)
    }
  }

  @Test func `a pre-cancelled sleep read throws cancellation before validating the window`() async {
    await withTaskGroup(of: Void.self) { group in
      group.cancelAll()
      group.addTask {
        let client = AppleHealthClient()
        await #expect(throws: CancellationError.self) {
          try await client.sleepSamples(in: empty)
        }
        await #expect(throws: CancellationError.self) {
          try await client.sleepSessions(wakingSince: .now, now: .now, calendar: .current)
        }
      }
    }
  }
}
