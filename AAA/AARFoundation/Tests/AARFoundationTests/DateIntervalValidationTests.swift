import AARFoundation
import Foundation
import Testing

@Test func `finite bounds permit both empty and nonempty windows`() {
  let start = Date(timeIntervalSinceReferenceDate: 0)
  #expect(DateInterval(start: start, duration: 0).hasFiniteBounds)
  #expect(DateInterval(start: start, duration: 1).hasFiniteBounds)
}

@Test func `finite bounds reject unbounded inputs and overflowing end dates`() {
  let start = Date(timeIntervalSinceReferenceDate: .greatestFiniteMagnitude)
  let unbounded = Date(timeIntervalSinceReferenceDate: .infinity)
  #expect(!DateInterval(start: unbounded, duration: 0).hasFiniteBounds)
  #expect(!DateInterval(start: start, duration: .infinity).hasFiniteBounds)
  #expect(!DateInterval(start: start, duration: .greatestFiniteMagnitude).hasFiniteBounds)
}
