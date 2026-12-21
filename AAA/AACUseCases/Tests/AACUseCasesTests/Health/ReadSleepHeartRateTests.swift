@testable import AACUseCases
@testable import AAMStorages
import AANModels
import Foundation
import Testing

struct ReadSleepHeartRateTests {
  @Test func `the first evening and a recording ending at wake survive the local store query`() async throws {
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { #expect(throws: Never.self) { try FileManager.default.removeItem(at: directory) } }
    let store = HealthMeasurementStore(storage: .init(directory: directory))
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    let now = try Date("2026-03-20T12:00:00Z", strategy: .iso8601)
    let history = try #require(ReadDailyHealthTrend(now: now, calendar: calendar))
    let today = calendar.startOfDay(for: now)
    let first = history.interval.start
    let oldest = DateInterval(start: first.addingTimeInterval(-3600), duration: 7200)
    let latest = DateInterval(start: today.addingTimeInterval(-3600), duration: 7200)
    let sleep = [
      first.addingTimeInterval(-86400): [DateInterval(start: first.addingTimeInterval(-90000), duration: 7200)],
      first: [oldest],
      today: [latest],
    ]
    let read = ReadSleepHeartRate(history: history, asleepByWakeDay: sleep)
    let query = try #require(read.queryInterval)
    #expect(query.start == oldest.start)
    #expect(query.end > latest.end)
    let full = try #require(HealthHistory.interval(through: now, calendar: calendar))
    let measurements = [
      heart(90, end: now.addingTimeInterval(-60)),
      heart(60, end: latest.end),
      heart(50, end: latest.start.addingTimeInterval(60)),
      heart(48, end: oldest.start.addingTimeInterval(60)),
    ]
    try await store.replace(measurements, for: .heartRate, in: full)
    let saved = try await store.measurements(for: .heartRate, in: query)
    guard case let .ready(assessment, readings, baseline) = try read.project(saved) else {
      Issue.record("Expected the verified sleep projection")
      return
    }
    #expect(readings == [.init(day: first, value: 48), .init(day: today, value: 55)])
    #expect(assessment.todayValue == readings.last?.value)
    #expect(assessment.status == .building)
    #expect(baseline == nil)
    #expect(try await store.baseline(for: .heartRate) == nil)
    #expect(try await store.measurements(for: .heartRate, in: full) == measurements)
  }

  @Test func `both screens follow sleep corrections even without a heart rate change`() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    let now = try Date("2026-03-20T12:00:00Z", strategy: .iso8601)
    let history = try #require(ReadDailyHealthTrend(now: now, calendar: calendar))
    let today = calendar.startOfDay(for: now)
    let days = (0 ... 5).map { today.addingTimeInterval(-Double($0) * 86400) }
    let samples = days.enumerated().map { index, day in
      heart(index == 0 ? 72 : 60, end: day.addingTimeInterval(120))
    }
    var sleep = Dictionary(uniqueKeysWithValues: days.map { ($0, [DateInterval(start: $0, duration: 600)]) })
    func current() throws -> SleepHeartRate {
      try ReadSleepHeartRate(history: history, asleepByWakeDay: sleep).project(samples)
    }
    guard case let .ready(todayResult, readings, baseline) = try current() else {
      Issue.record("Expected sleep medians")
      return
    }
    #expect(todayResult.todayValue == readings.last?.value)
    #expect(todayResult.status == .compared(difference: 12, position: .aboveRange))
    #expect(baseline?.window == .oneWeek)
    #expect(baseline?.range.median == todayResult.baselineMedian)
    sleep[today] = nil
    guard case let .ready(missing, remaining, unchanged) = try current() else {
      Issue.record("Expected a baseline without a current reading")
      return
    }
    #expect(remaining == Array(readings.dropLast()))
    #expect(missing.todayValue == nil)
    #expect(missing.status == .noCurrentReading)
    #expect(unchanged == baseline)
    sleep[days[1]] = nil
    guard case let .ready(building, reduced, removed) = try current() else {
      Issue.record("Expected an insufficient history")
      return
    }
    #expect(reduced.count == 4)
    #expect(building.status == .building)
    #expect(removed == nil)
  }

  @Test func `no visible sleep needs no measurement query and never substitutes a daytime value`() async throws {
    let history = try #require(ReadDailyHealthTrend(now: .now, calendar: .current))
    let read = ReadSleepHeartRate(history: history, asleepByWakeDay: [:])
    #expect(read.queryInterval == nil)
    let empty = try await read(heartRevision: UUID())
    #expect(empty == .ready(
      assessment: .init(todayValue: nil, status: .building, window: nil),
      readings: [],
      baseline: nil
    ))
  }

  private func heart(_ value: Double, end: Date) -> HealthMeasurement {
    HealthMeasurement(
      metric: .heartRate, healthKitUUID: UUID(), ordinal: 0, startDate: end.addingTimeInterval(-60), endDate: end,
      value: value, sourceIdentifier: "test", deviceIdentifier: "Watch"
    )
  }
}
