@testable import AABDevelop
import AACUseCases
import Foundation
import Testing

@MainActor
struct TodayLoadHistoryTests {
  @Test func `late completions do not replace newer attempts or leak across windows`() {
    let history = TodayLoadHistory()
    let otherWindow = TodayLoadHistory()
    let start = Date.now
    let ids = (0 ..< 25).map { _ in UUID() }
    func record(_ index: Int) {
      history.record(
        attempt: (ids[index], start.addingTimeInterval(Double(index))),
        result: ("manual", "completed"), total: .milliseconds(1), milestones: [], trace: TodayLoadTrace()
      )
    }

    for index in ids.indices.reversed() {
      record(index)
    }
    record(12)

    #expect(history.reports.map(\.id) == Array(ids.suffix(20).reversed()))
    #expect(otherWindow.reports.isEmpty)
  }
}
