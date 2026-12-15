import AARFoundation
import Foundation
import Testing

@Test(arguments: [23, 24, 25])
func `adjacent day windows count a boundary instant only once`(hours: Int) {
  let start = Date(timeIntervalSinceReferenceDate: 0)
  let day = DateInterval(start: start, duration: TimeInterval(hours * 3600))
  let next = DateInterval(start: day.end, duration: 86400)

  #expect(day.halfOpenRange.contains(day.start))
  #expect(day.halfOpenRange.contains(day.end.addingTimeInterval(-0.001)))
  #expect(!day.halfOpenRange.contains(day.end))
  #expect(next.halfOpenRange.contains(day.end))
}

@Test func `a zero duration window contains no instant`() {
  let window = DateInterval(start: Date(timeIntervalSinceReferenceDate: 0), duration: 0)
  #expect(window.halfOpenRange.isEmpty)
}
