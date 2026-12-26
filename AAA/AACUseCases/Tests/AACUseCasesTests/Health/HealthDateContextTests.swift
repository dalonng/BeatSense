import AACUseCases
import Foundation
import Testing

struct HealthDateContextTests {
  @Test func `reuse follows absolute time through the repeated daylight saving hour`() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
    // Local time goes from 01:59:59 EDT to 01:00:00 EST while the cutoff advances.
    let transition = try Date("2026-11-01T06:00:00Z", strategy: .iso8601)
    let earlier = HealthDateContext(now: transition - 1, calendar: calendar)
    let later = HealthDateContext(now: transition, calendar: calendar)

    #expect(earlier.canReuseReadings(from: earlier))
    #expect(later.canReuseReadings(from: earlier))
    #expect(!earlier.canReuseReadings(from: later))
  }

  @Test func `reuse stops at local midnight even within the same UTC day`() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "Asia/Tokyo"))
    let midnight = try Date("2026-06-10T15:00:00Z", strategy: .iso8601)
    let previous = HealthDateContext(now: midnight - 60, calendar: calendar)

    #expect(HealthDateContext(now: midnight - 1, calendar: calendar).canReuseReadings(from: previous))
    #expect(!HealthDateContext(now: midnight, calendar: calendar).canReuseReadings(from: previous))
  }

  @Test func `reuse respects zone and calendar identity but ignores the first weekday`() throws {
    let now = try Date("2026-06-10T03:00:00Z", strategy: .iso8601)
    var tokyo = Calendar(identifier: .gregorian)
    tokyo.timeZone = try #require(TimeZone(identifier: "Asia/Tokyo"))
    tokyo.firstWeekday = 1
    let previous = HealthDateContext(now: now, calendar: tokyo)
    var seoul = tokyo
    seoul.timeZone = try #require(TimeZone(identifier: "Asia/Seoul"))
    var japanese = Calendar(identifier: .japanese)
    japanese.timeZone = tokyo.timeZone

    for calendar in [seoul, japanese] {
      let current = HealthDateContext(now: now, calendar: calendar)
      #expect(current.day.interval == previous.day.interval)
      #expect(!current.canReuseReadings(from: previous))
    }
    tokyo.firstWeekday = 2
    #expect(HealthDateContext(now: now, calendar: tokyo).canReuseReadings(from: previous))
  }
}
