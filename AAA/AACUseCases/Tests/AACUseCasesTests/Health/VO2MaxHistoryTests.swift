@testable import AACUseCases
@testable import AAMStorages
import AANModels
import Foundation
import Testing

struct VO2MaxHistoryTests {
  private func sample(
    _ value: Double, at date: Date, source: String = "watch", model: String? = "A"
  ) -> HealthMeasurement {
    HealthMeasurement(
      metric: .vo2Max, healthKitUUID: UUID(), ordinal: 0, startDate: date, endDate: date,
      value: value, sourceIdentifier: source, deviceIdentifier: model
    )
  }

  @Test func `latest valid estimate survives sparse days and compares only with earlier matched days`() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    let now = try Date("2026-12-19T12:00:00Z", strategy: .iso8601)
    let trend = try #require(ReadDailyHealthTrend(now: now, calendar: calendar))
    let history = try #require(HealthHistory.interval(through: now, calendar: calendar))
    #expect(trend.queryInterval(for: .vo2Max) == history)
    #expect(trend.readToday.queryInterval(for: .vo2Max) == history)
    #expect(trend.interval(for: .vo2Max).start == history.start)
    #expect(trend.interval(for: .heartRate) == trend.interval)
    func date(_ age: Int) -> Date {
      now.addingTimeInterval(-Double(age) * 86400)
    }
    let invalid = [
      sample(42, at: now), sample(0, at: date(1)), sample(.infinity, at: date(2)),
      sample(-1, at: date(3)), sample(50, at: history.start - 1),
    ]
    #expect(trend.readToday(.vo2Max, from: invalid).reading == .empty)
    #expect(trend(.vo2Max, from: invalid).readings.isEmpty)

    let readings = (invalid + [
      sample(46, at: date(31)), sample(70, at: date(31) - 10),
      sample(38, at: date(42)), sample(80, at: date(42) - 20), sample(39, at: date(48)),
      sample(75, at: date(51), source: "other"), sample(74, at: date(53), model: nil),
      sample(40, at: date(56)), sample(41, at: date(71)), sample(42, at: history.start),
    ]).sorted { $0.endDate > $1.endDate }
    let today = trend.readToday(.vo2Max, from: readings)
    let baseline = try #require(today.baseline)
    #expect(baseline.window == .ninetyDays)
    #expect(baseline.validDays == 5)
    #expect(baseline.range.median == 40)
    #expect(today.reading == .vo2Max(
      .init(millilitersPerKilogramPerMinute: 46, date: date(31)),
      assessment: .init(
        todayValue: 46, status: .compared(difference: 6, position: .aboveRange), window: .ninetyDays, baselineMedian: 40
      )
    ))
    let chart = trend(.vo2Max, from: readings)
    #expect(chart.baseline == baseline)
    #expect(chart.readings.map(\.value) == [42, 41, 40, 74, 75, 39, 38, 46])
    #expect(trend(.vo2Max, from: readings.filter { $0.endDate != history.start }).baseline == nil)
  }

  @Test func `an empty delta across midnight retires the oldest day and its baseline without losing raw history`()
    async throws
  {
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { #expect(throws: Never.self) { try FileManager.default.removeItem(at: directory) } }
    let store = HealthMeasurementStore(storage: .init(directory: directory))
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
    let now = try Date("2026-03-08T15:00:00Z", strategy: .iso8601)
    let trend = try #require(ReadDailyHealthTrend(now: now, calendar: calendar))
    let window = trend.queryInterval(for: .vo2Max)
    let samples = try [10, 21, 33, 55, 75, 89].map { age in
      try sample(42, at: #require(calendar.date(byAdding: .day, value: -age, to: now)))
    }
    let full = HealthMeasurementChanges(
      scope: .fullWindow, measurements: samples,
      cursor: .init(anchor: Data([1]), predicateStart: window.start, window: window)
    )
    try await store.apply(full, for: .vo2Max, in: window, timeZone: calendar.timeZone) { trend(.vo2Max, from: $0) }
    let saved = try await store.trend(for: .vo2Max)
    #expect(saved.baseline?.window == .ninetyDays)
    #expect(saved.readings.count == 6)
    let next = try #require(ReadDailyHealthTrend(now: trend.interval.end, calendar: calendar))
    let newWindow = next.queryInterval(for: .vo2Max)
    let delta = HealthMeasurementChanges(
      scope: .incremental(replacedParents: []), measurements: [],
      cursor: .init(anchor: Data([2]), predicateStart: window.start, window: newWindow)
    )
    let changed = try await store.apply(delta, for: .vo2Max, in: newWindow, timeZone: calendar.timeZone) {
      next(.vo2Max, from: $0)
    }
    #expect(changed)
    let updated = try await store.trend(for: .vo2Max)
    #expect(updated.baseline == nil)
    #expect(updated.readings == Array(saved.readings.dropFirst()))
    #expect(try await store.measurements(for: .vo2Max, in: window) == samples)
    #expect(try await store.cursor(for: .vo2Max) == delta.cursor)
  }
}
