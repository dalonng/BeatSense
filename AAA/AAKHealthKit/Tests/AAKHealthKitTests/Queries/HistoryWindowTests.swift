@testable import AAKHealthKit
import AANModels
import Foundation
import HealthKit
import Testing

struct HistoryWindowTests {
  @Test func `upgrade expands the import once and later launches reuse the 90 day predicate across DST`() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "America/Los_Angeles"))
    let now = try Date("2026-03-09T19:00:00Z", strategy: .iso8601)
    let window = try #require(HealthHistory.interval(through: now, calendar: calendar))
    #expect(window.end == now)
    #expect(calendar.component(.hour, from: window.start) == 0)
    #expect(calendar.dateComponents([.day], from: window.start, to: calendar.startOfDay(for: now)).day == 89)
    let shortStart = try #require(calendar.date(byAdding: .day, value: 60, to: window.start))
    let old = try MeasurementAnchor(start: shortStart, value: HKQueryAnchor(fromValue: 1))
      .cursor(in: DateInterval(start: shortStart, end: now))
    #expect(MeasurementAnchor.resume(old, in: window, earliest: nil) == nil)
    let cursor = try MeasurementAnchor(start: window.start, value: HKQueryAnchor(fromValue: 2)).cursor(in: window)
    let next = try #require(HealthHistory.interval(through: now.addingTimeInterval(86400), calendar: calendar))
    #expect(MeasurementAnchor.resume(cursor, in: next, earliest: nil)?.start == window.start)
  }

  @Test func `older sync respects each access boundary and replays when more history becomes visible`() throws {
    let cutoff = try Date("2026-01-01T00:00:00Z", strategy: .iso8601)
    let earliest = cutoff.addingTimeInterval(-3650 * 86400)
    let limited = cutoff.addingTimeInterval(-150 * 86400)
    func window(_ authorized: Date?) -> DateInterval? {
      HealthKitDataSource.olderHistoryWindow(before: cutoff, permitted: earliest, authorized: authorized)
    }
    #expect(window(cutoff) == nil)
    #expect(window(cutoff.addingTimeInterval(86400)) == nil)
    #expect(window(.distantPast)?.start == earliest)
    let full = try #require(window(nil))
    #expect(full == DateInterval(start: earliest, end: cutoff))
    let partial = try #require(window(limited))
    #expect(partial == DateInterval(start: limited, end: cutoff))
    let saved = try MeasurementAnchor(start: limited, value: HKQueryAnchor(fromValue: 2)).cursor(in: partial)
    let moved = DateInterval(start: limited, end: cutoff.addingTimeInterval(86400))
    #expect(MeasurementAnchor.resume(saved, in: moved, earliest: limited)?.start == limited)
    #expect(MeasurementAnchor.resume(saved, in: full, earliest: earliest) == nil)
    let reduced = try #require(window(limited.addingTimeInterval(86400)))
    #expect(MeasurementAnchor.resume(saved, in: reduced, earliest: reduced.start) == nil)
  }

  @Test func `nearby sleep corrections coalesce but distant changes do not reread the intervening history`() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    let today = calendar.startOfDay(for: .now)
    func day(_ offset: Int) -> Date {
      today.addingTimeInterval(Double(offset) * 86400)
    }
    let history = DateInterval(start: day(-89), end: today.addingTimeInterval(3600))
    let ranges = try HealthKitDataSource.affectedWakeDays(
      [day(-90), day(-6), day(-4), today], in: history, calendar: calendar
    )
    #expect(ranges == [day(-89) ... day(-89), day(-7) ... day(-3), day(-1) ... today])
    #expect(try HealthKitDataSource.affectedWakeDays([], in: history, calendar: calendar).isEmpty)
  }
}
