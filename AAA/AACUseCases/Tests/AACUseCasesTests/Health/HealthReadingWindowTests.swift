@testable import AACUseCases
import AANModels
import Foundation
import Testing

struct HealthReadingWindowTests {
  @Test func `recent readings keep the same local clock time across daylight saving transitions`() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
    for (timestamp, hours) in [("2026-03-10T16:30:00Z", 167), ("2026-11-03T17:30:00Z", 169)] {
      let now = try Date(timestamp, strategy: .iso8601)
      let today = try #require(ReadTodayHealth(now: now, calendar: calendar))
      let expected = DateInterval(start: now.addingTimeInterval(-Double(hours) * 3600), end: now)
      #expect(today.queryInterval(for: .heartRate) == expected)
      #expect(today.queryInterval(for: .bloodOxygen) == expected)
    }
  }

  @Test func `HRV uses two hour local periods even when the clock repeats an hour`() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
    let periods = [
      ("2026-11-01T03:59:59Z", 11),
      ("2026-11-01T04:00:00Z", 0),
      ("2026-11-01T05:59:59Z", 0),
      ("2026-11-01T06:59:59Z", 0),
      ("2026-11-01T07:00:00Z", 1),
    ]
    #expect(PersonalHealthBaseline.periodCount == 12)
    for (timestamp, period) in periods {
      let date = try Date(timestamp, strategy: .iso8601)
      #expect(PersonalHealthBaseline.period(for: date, calendar: calendar) == period)
    }
  }
}
