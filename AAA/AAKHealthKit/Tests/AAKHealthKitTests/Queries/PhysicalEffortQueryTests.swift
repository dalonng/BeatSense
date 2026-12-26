@testable import AAKHealthKit
import AANModels
import Foundation
import HealthKit
import Testing

struct PhysicalEffortQueryTests {
  private var calendar: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    return calendar
  }

  private let start = Date(timeIntervalSinceReferenceDate: 0)

  @Test func `a resumed query with unchanged data needs no sample reads`() throws {
    let visible = DateInterval(start: start, duration: 3600)
    let plan = try PhysicalEffortQuery(visible: visible, calendar: calendar, previous: anchor(at: start))
    #expect(plan.scope == .incremental(days: []))
    #expect(!plan.usesPageSamples)
    #expect(try plan.rereadIntervals().isEmpty)
  }

  @Test func `backfilled intervals merge adjacent local days across DST and clip both visibility boundaries`() throws {
    var calendar = calendar
    calendar.timeZone = try #require(TimeZone(identifier: "America/Los_Angeles"))
    let days = try (6 ... 12).map { day in
      try #require(calendar.date(from: .init(year: 2026, month: 3, day: day)))
    }
    let visible = DateInterval(start: days[0] + 3600, end: days[6] - 3600)
    var plan = try PhysicalEffortQuery(visible: visible, calendar: calendar, previous: anchor(at: visible.start))
    try plan.record([
      sample(days[5], days[6]), sample(days[2] - 30, days[2] + 30),
    ], deleted: false)
    try plan.record([
      sample(days[0], days[1]), sample(days[2], days[3]), sample(days[4], days[4]),
      sample(days[0] - 30, visible.start), sample(visible.end, days[6]),
    ], deleted: false)

    #expect(plan.scope == .incremental(days: [days[0], days[1], days[2], days[5]]))
    #expect(try plan.rereadIntervals() == [
      DateInterval(start: visible.start, end: days[3]), DateInterval(start: days[5], end: visible.end),
    ])
  }

  @Test(arguments: [false, true])
  func `a later deletion invalidates all prior pages and requests a full replacement`(initial: Bool) throws {
    let visible = DateInterval(start: start, duration: 86400 * 5)
    var plan = try PhysicalEffortQuery(
      visible: visible, calendar: calendar, previous: initial ? nil : anchor(at: start)
    )
    try plan.record([sample(start, start + 60)], deleted: false)
    #expect(plan.usesPageSamples == initial)
    try plan.record([], deleted: true)
    try plan.record([sample(start + 3600, start + 3660)], deleted: false)
    #expect(!plan.usesPageSamples)
    #expect(plan.scope == .fullWindow)
    #expect(try plan.rereadIntervals() == [visible])
  }

  @Test func `a future parent in the first page is reconciled when the cutoff moves without another change`() throws {
    let midnight = start + 86400
    let first = DateInterval(start: start, end: midnight - 60)
    var plan = try PhysicalEffortQuery(visible: first, calendar: calendar, previous: nil)
    try plan.record([sample(midnight - 120, midnight + 90)], deleted: false)
    #expect(plan.usesPageSamples)
    #expect(plan.deferred == DateInterval(start: first.end, end: midnight + 90))
    let cursor = try anchor(at: start, deferred: plan.deferred).cursor(in: first)

    let second = DateInterval(start: start, end: midnight + 30)
    let resumed = try #require(PhysicalEffortAnchor.resume(cursor, in: second, earliest: nil))
    #expect(resumed.query.value == anchor(at: start).query.value)
    let next = try PhysicalEffortQuery(visible: second, calendar: calendar, previous: resumed)
    #expect(next.scope == .incremental(days: [start, midnight]))
    #expect(try next.rereadIntervals() == [second])
    #expect(next.deferred == DateInterval(start: second.end, end: midnight + 90))

    let third = DateInterval(start: start, end: midnight + 180)
    let last = try PhysicalEffortQuery(
      visible: third, calendar: calendar, previous: anchor(at: start, deferred: next.deferred)
    )
    #expect(last.scope == .incremental(days: [midnight]))
    #expect(last.deferred == nil)
  }

  @Test func `a wholly future observation waits without rereading the current day`() throws {
    let interval = DateInterval(start: start, duration: 3600)
    let future = DateInterval(start: interval.end + 120, duration: 60)
    var plan = try PhysicalEffortQuery(visible: interval, calendar: calendar, previous: anchor(at: start))
    try plan.record([sample(future.start, future.end)], deleted: false)
    #expect(plan.deferred == future)
    #expect(try plan.rereadIntervals().isEmpty)
  }

  @Test func `an invalid anchor or changed authorization boundary cannot be resumed`() throws {
    let interval = DateInterval(start: start, duration: 3600)
    let limited = start + 100
    let saved = try anchor(at: limited).cursor(in: interval)
    #expect(PhysicalEffortAnchor.resume(saved, in: interval, earliest: limited) != nil)
    #expect(PhysicalEffortAnchor.resume(saved, in: interval, earliest: limited + 1) == nil)
    #expect(PhysicalEffortAnchor.resume(saved, in: interval, earliest: nil) == nil)
    let invalid = HealthMeasurementCursor(anchor: Data([1, 2, 3]), predicateStart: limited, window: interval)
    #expect(PhysicalEffortAnchor.resume(invalid, in: interval, earliest: limited) == nil)
  }

  private func anchor(at date: Date, deferred: DateInterval? = nil) -> PhysicalEffortAnchor {
    PhysicalEffortAnchor(query: MeasurementAnchor(start: date, value: HKQueryAnchor(fromValue: 42)), deferred: deferred)
  }

  private func sample(_ start: Date, _ end: Date) -> HKQuantitySample {
    HKQuantitySample(
      type: HKQuantityType(.physicalEffort), quantity: HKQuantity(unit: HKUnit(from: "kcal/kg.hr"), doubleValue: 4),
      start: start, end: end
    )
  }
}
