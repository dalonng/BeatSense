@testable import AAKHealthKit
import Foundation
import Testing

struct AppleHealthAgeTests {
  @Test func `completed months change on the local date even if the birth date carries a time zone`() throws {
    let zone = try #require(TimeZone(identifier: "America/Los_Angeles"))
    let birth = DateComponents(timeZone: .gmt, year: 2026, month: 1, day: 13)
    let midnight = try Date("2026-05-13T07:00:00Z", strategy: .iso8601)
    let before = midnight.addingTimeInterval(-1)
    #expect(HealthKitDataSource.ageInMonths(born: birth, asOf: before, timeZone: zone) == 3)
    #expect(HealthKitDataSource.ageInMonths(born: birth, asOf: midnight, timeZone: zone) == 4)
    #expect(HealthKitDataSource.ageInMonths(born: birth, asOf: before, timeZone: .gmt) == 4)
  }

  @Test func `newborns and leap day birthdays count complete Gregorian months`() throws {
    let birth = DateComponents(year: 2024, month: 2, day: 29)
    let firstDay = try Date("2024-02-29T12:00:00Z", strategy: .iso8601)
    let birthday = try Date("2025-02-28T00:00:00Z", strategy: .iso8601)
    let before = birthday.addingTimeInterval(-1)
    #expect(HealthKitDataSource.ageInMonths(born: birth, asOf: firstDay, timeZone: .gmt) == 0)
    #expect(HealthKitDataSource.ageInMonths(born: birth, asOf: before, timeZone: .gmt) == 11)
    #expect(HealthKitDataSource.ageInMonths(born: birth, asOf: birthday, timeZone: .gmt) == 12)
  }

  @Test(arguments: [
    DateComponents(),
    DateComponents(year: 2024, month: 1),
    DateComponents(year: 2025, month: 2, day: 29),
    DateComponents(year: 2026, month: 1, day: 2),
  ]) func `incomplete invalid and future birth dates yield no age`(birth: DateComponents) throws {
    let now = try Date("2026-01-01T12:00:00Z", strategy: .iso8601)
    #expect(HealthKitDataSource.ageInMonths(born: birth, asOf: now, timeZone: .gmt) == nil)
  }
}
