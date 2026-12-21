@testable import AAAFeatures
import AACUseCases
import AANModels
import Foundation
import Testing

@MainActor
struct TrendsViewModelTests {
  @Test func `verified nights remain visible without a session today or a heart rate reading`() throws {
    let app = AppViewModel()
    let calendar = Calendar.current
    let yesterday = try #require(calendar.date(byAdding: .day, value: -1, to: .now))
    let earlier = DailyHealthValue(day: calendar.startOfDay(for: yesterday), value: 7.5 * 3600)
    let update = RefreshHealthHistory.Update.sleep(nil, durations: [earlier])
    app.today.apply(update)
    app.trends.apply(update)
    app.trends.apply(.sleepHeartRate(.failed))
    app.trends.apply(.readingMeasurements)
    #expect(app.today.sleepState == .empty)
    #expect(app.trends.sleepDuration == .readings([earlier]))
    #expect(app.trends.loadID == nil)

    app.trends.apply(.sleep(nil, durations: []))
    #expect(app.trends.sleepDuration == .readings([]))
  }

  @Test func `sleep errors and calendar changes invalidate the previous duration series`() throws {
    let model = TrendsViewModel()
    let calendar = Calendar.current
    let yesterday = try #require(calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: .now)))
    let verified = RefreshHealthHistory.Update.sleep(nil, durations: [.init(day: yesterday, value: 28800)])
    model.apply(verified)
    model.apply(.sleepFailed)
    #expect(model.sleepDuration == .failed)
    model.apply(verified)
    model.calendarDidChange()
    #expect(model.sleepDuration == nil)
    model.apply(verified)
    model.apply(.failed)
    #expect(model.sleepDuration == nil)
  }

  @Test func `sleep heart rate is shared with Today without triggering an independent trend read`() async throws {
    let app = AppViewModel()
    let day = Calendar.current.startOfDay(for: .now)
    let result = SleepHeartRate.ready(
      assessment: .init(todayValue: 55, status: .building, window: nil),
      readings: [.init(day: day, value: 55)], baseline: nil
    )
    app.today.apply(.sleepHeartRate(result))
    app.trends.apply(.sleepHeartRate(result))
    #expect(app.trends.sleepHeartRate == app.today.sleepHeartRate)
    #expect(app.trends.loadID == nil)

    app.trends.apply(.synchronized([]))
    let previous = try #require(app.trends.loadID)
    app.trends.calendarDidChange()
    await app.trends.load(id: previous)
    #expect(app.trends.loadID == nil)
    #expect(app.trends.phase == .loading)
    #expect(app.trends.sleepHeartRate == .loading)
    app.trends.apply(.sleepHeartRate(result))
    app.trends.apply(.failed)
    #expect(app.trends.sleepHeartRate == .loading)
  }

  @Test(arguments: TrendsPeriod.allCases)
  func `sleep trend windows use local wake dates across daylight saving time`(period: TrendsPeriod) throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "America/Los_Angeles"))
    let end = try #require(calendar.date(from: .init(year: 2026, month: 3, day: 10)))
    let interval = try #require(period.interval(endingAt: end, calendar: calendar))
    #expect(interval.end == end)
    #expect(interval.start == calendar.startOfDay(for: interval.start))
    #expect(interval.duration == Double(period.rawValue * 24 - 1) * 3600)
  }

  @Test func `only a complete measurement round schedules a local read and sleep is independent`() throws {
    let model = TrendsViewModel()
    model.apply(.readingMeasurements)
    model.apply(.sleepFailed)
    model.apply(.measurement(.heartRate, .empty))
    #expect(model.loadID == nil)
    model.apply(.synchronized([.heartRate]))
    let loadID = try #require(model.loadID)
    model.apply(.sleep(nil, durations: []))
    #expect(model.loadID == loadID)
    model.apply(.readingMeasurements)
    #expect(model.loadID == nil)
  }

  @Test func `a new measurement round ignores an old refresh without clearing ready content`() async throws {
    let model = TrendsViewModel()
    model.apply(.readingMeasurements)
    model.apply(.synchronized([]))
    let id = try #require(model.loadID)
    model.apply(.readingMeasurements)
    await model.load(id: id)
    #expect(model.loadID == nil)
    #expect(model.isLoading)
    guard case .loading = model.phase else {
      Issue.record("A superseded load changed the phase.")
      return
    }
  }

  @Test func `cancellation leaves a local read pending and failures do not reuse older readings`() async throws {
    let model = TrendsViewModel()
    model.apply(.readingMeasurements)
    model.apply(.synchronized([]))
    let id = try #require(model.loadID)
    let load = Task { await model.load(id: id) }
    load.cancel()
    await load.value
    #expect(model.loadID == id)
    await model.load(id: id)
    guard case let .ready(snapshot) = model.phase else {
      Issue.record("Expected individual metric errors.")
      return
    }
    for metric in TodayHealthMetric.allCases {
      #expect(snapshot.series[metric] == .failed)
    }
    #expect(model.loadID == nil)
    #expect(!model.isLoading)
    model.retryRead()
    #expect(model.loadID == nil)
    #expect(!model.isLoading)
    model.apply(.failed)
    #expect(model.phase == .failed)
    #expect(model.synchronized.isEmpty)
  }
}
