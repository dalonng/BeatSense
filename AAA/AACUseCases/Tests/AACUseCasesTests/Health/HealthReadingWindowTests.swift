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

  @Test func `a repeated hour belongs to one local wake day`() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
    let now = try Date("2026-11-01T15:00:00Z", strategy: .iso8601)
    let today = try #require(ReadTodayHealth(now: now, calendar: calendar))
    let interval = try DateInterval(
      start: Date("2026-11-01T03:00:00Z", strategy: .iso8601),
      end: Date("2026-11-01T12:00:00Z", strategy: .iso8601)
    )
    let day = calendar.startOfDay(for: now)
    let samples = try [("2026-11-01T05:30:00Z", 40.0), ("2026-11-01T06:30:00Z", 60.0)].map { timestamp, value in
      let date = try Date(timestamp, strategy: .iso8601)
      return HealthMeasurement(
        metric: .heartRateVariability,
        healthKitUUID: UUID(),
        ordinal: 0,
        startDate: date,
        endDate: date,
        value: value,
        sourceIdentifier: "watch",
        deviceIdentifier: nil
      )
    }
    #expect(today(.heartRateVariability, from: samples, asleepByWakeDay: [day: [interval]]).sleepMedians == [day: 50])
  }
}
