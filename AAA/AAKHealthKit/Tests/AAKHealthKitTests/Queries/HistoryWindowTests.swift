@testable import AAKHealthKit
import AANModels
import Foundation
import HealthKit
import Testing

struct HistoryWindowTests {
  @Test func `foreground queries clip visibility without replacing the original access date`() throws {
    let start = Date(timeIntervalSinceReferenceDate: 1000)
    let requested = DateInterval(start: start, duration: 3600)
    func window(_ earliest: Date?) -> HealthKitDataSource.QueryWindow? {
      HealthKitDataSource.QueryWindow(in: requested, earliestAuthorized: earliest)
    }

    #expect(window(nil)?.visible == requested)
    let earlier = start.addingTimeInterval(-60)
    let full = try #require(window(earlier))
    #expect(full.visible == requested)
    #expect(full.earliestAuthorized == earlier)
    let limited = start.addingTimeInterval(60)
    #expect(window(limited)?.visible == DateInterval(start: limited, end: requested.end))
    #expect(window(requested.end) == nil)
    #expect(window(requested.end.addingTimeInterval(1)) == nil)
  }

  @Test func `sleep corrections include the preceding local day across both daylight saving transitions`() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "America/Los_Angeles"))
    for (midnight, hours) in [("2026-03-09T07:00:00Z", 23), ("2026-11-02T08:00:00Z", 25)] {
      let day = try Date(midnight, strategy: .iso8601)
      let previous = day.addingTimeInterval(-Double(hours) * 3600)
      let history = DateInterval(start: previous.addingTimeInterval(-86400), end: day)
      let ranges = try HealthKitDataSource.affectedWakeDays([day], in: history, calendar: calendar)
      #expect(ranges == [previous ... day])
    }
  }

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

  @Test func `repair missing chart intervals once alongside an anchored delta`() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "Asia/Tokyo"))
    let now = try Date("2026-01-01T23:00:00Z", strategy: .iso8601)
    let history = try #require(HealthHistory.interval(through: now, calendar: calendar))
    let today = calendar.startOfDay(for: now)
    let yesterday = try #require(calendar.date(byAdding: .day, value: -1, to: today))
    let normal = HealthKitDataSource.RecentSleepWindow(history: history, calendar: calendar, requiredWakeDays: [])
    #expect(normal.requiredWakeDays.isEmpty)
    let upgrade = HealthKitDataSource.RecentSleepWindow(history: history, calendar: calendar, requiredWakeDays: [today])
    #expect(upgrade.requiredWakeDays == [today])
    let changed = upgrade.requiredWakeDays.union([today])
    #expect(try HealthKitDataSource.affectedWakeDays(changed, in: history, calendar: calendar) == [yesterday ... today])
  }
}
