@testable import AAJServices
import AAKHealthKit
import AANModels
import Foundation
import Testing

struct LongevityRepositoryTests {
  private let first = Date(timeIntervalSinceReferenceDate: 0)
  private let day: TimeInterval = 86400
  private var calendar: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    return calendar
  }

  private var cache: LongevityDailyCache {
    let window = DateInterval(start: first, duration: 5 * day)
    return LongevityDailyCache(
      daily: [first: 5, first + day: 0, first + 2 * day: 24, first + 4 * day: 16],
      cursor: .init(anchor: Data([1]), predicateStart: first, window: window),
      calendarIdentifier: String(describing: calendar.identifier), timeZoneIdentifier: calendar.timeZone.identifier
    )
  }

  private var sleepCache: LongevitySleepCache {
    let window = DateInterval(start: first - day, end: first + 4 * day)
    let night = LongevitySleepDay(duration: 8 * 3600, midpoint: 3 * 3600)
    return LongevitySleepCache(
      daily: [first: night, first + day: night, first + 3 * day: night],
      cursor: SleepHistoryCursor(
        query: .init(anchor: Data([1]), predicateStart: window.start, window: window),
        timeZone: calendar.timeZone, sampleDays: [UUID(): first - day]
      ),
      calendarIdentifier: String(describing: calendar.identifier)
    )
  }

  @Test func `sleep rolls by wake day and keeps the preceding night only in the deletion index`() throws {
    let stored = sleepCache
    let interval = DateInterval(start: first + day, end: first + 5 * day)
    let base = try #require(stored.usable(in: interval, calendar: calendar))
    #expect(Set(base.daily.keys) == [first + day, first + 3 * day])
    #expect(base.cursor == stored.cursor)
    var shifted = calendar
    shifted.timeZone = try #require(TimeZone(identifier: "Asia/Tokyo"))
    #expect(stored.usable(in: interval, calendar: shifted) == nil)
    #expect(stored.usable(in: stored.cursor.query.window, calendar: calendar) == nil)
  }

  @Test func `reconciling sleep replaces only the affected wake days and clears missing nights`() throws {
    let stored = sleepCache
    let revised = first + 2 * day
    let summary = SleepSummary(
      startDate: revised - 3600, endDate: revised + 7 * 3600, stageDurations: [.asleep: 7 * 3600]
    )
    let batch = SleepHistoryChanges.Batch(wakeDays: first + day ... revised, summaries: [summary])
    let updated = try LongevityRepository.mergeSleep(base: stored, batches: [batch]) { summaries in
      #expect(summaries == [summary])
      return [revised: LongevitySleepDay(duration: summary.asleepDuration, midpoint: 3 * 3600)]
    }
    #expect(updated[first] == stored.daily[first])
    #expect(updated[first + day] == nil)
    #expect(updated[revised] == LongevitySleepDay(duration: 7 * 3600, midpoint: 3 * 3600))
    #expect(updated[first + 3 * day] == stored.daily[first + 3 * day])
    let empty = SleepHistoryChanges.Batch(wakeDays: first ... first + 4 * day, summaries: [])
    let cleared = try LongevityRepository.mergeSleep(base: stored, batches: [empty]) { _ in [:] }
    #expect(cleared.isEmpty)
  }

  @Test func `a new day trims both the preview and unchanged delta without dropping recorded zeros`() throws {
    let shifted = DateInterval(start: first + day, duration: 5 * day)
    let base = try #require(cache.usable(in: shifted, calendar: calendar))
    #expect(base.cursor == cache.cursor)
    #expect(base.daily == [first + day: 0, first + 2 * day: 24, first + 4 * day: 16])
    let unchanged = try LongevityRepository.mergeDaily(base: base, scope: .incremental(days: []), projected: [:])
    #expect(unchanged == base.daily)
  }

  @Test func `backfills and corrections replace days including a day whose last valid sample disappeared`() throws {
    let changed: Set<Date> = [first + 2 * day, first + 3 * day, first + 4 * day]
    let updated = try LongevityRepository.mergeDaily(
      base: cache, scope: .incremental(days: changed), projected: [first + 2 * day: 12, first + 3 * day: 4]
    )
    #expect(updated == [first: 5, first + day: 0, first + 2 * day: 12, first + 3 * day: 4])
  }

  @Test func `a rebuild replaces all totals and an empty visible window clears the previous values`() throws {
    let replacement = [first: 3.25]
    #expect(try LongevityRepository
      .mergeDaily(base: cache, scope: .fullWindow, projected: replacement) == replacement)
    #expect(try LongevityRepository.mergeDaily(base: cache, scope: .fullWindow, projected: [:]).isEmpty)
  }

  @Test func `an incremental refresh must have a base and cover all projected dates`() {
    let scope = LongevityDailyScope.incremental(days: [first])
    #expect(throws: AppleHealthError.queryFailed) {
      try LongevityRepository.mergeDaily(base: nil, scope: scope, projected: [:])
    }
    #expect(throws: AppleHealthError.queryFailed) {
      try LongevityRepository.mergeDaily(base: cache, scope: scope, projected: [first + day: 1])
    }
  }

  @Test func `incompatible calendar time zone clock rollback and expired windows cannot resume`() {
    let window = cache.cursor.window
    var shifted = calendar
    shifted.timeZone = TimeZone(secondsFromGMT: 3600) ?? .gmt
    #expect(cache.usable(in: window, calendar: shifted) == nil)
    var other = Calendar(identifier: .iso8601)
    other.timeZone = .gmt
    #expect(cache.usable(in: window, calendar: other) == nil)
    #expect(cache.usable(in: .init(start: first, end: window.end - 1), calendar: calendar) == nil)
    #expect(cache.usable(in: .init(start: first - day, end: window.end), calendar: calendar) == nil)
    #expect(cache.usable(in: .init(start: window.end, duration: 5 * day), calendar: calendar) == nil)
  }
}
