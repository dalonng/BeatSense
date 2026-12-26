@testable import AAAFeatures
@testable import AACUseCases
import AANModels
import Foundation
import Testing

@MainActor
struct TrendsViewModelTests {
  private let context = HealthDateContext(now: .now, calendar: .current)

  @Test func `the window can show a local chart before first tab selection and replace it after sync`() async throws {
    let app = AppViewModel()
    let model = app.trends
    let revision = app.clock.revision
    #expect(model.pendingRead == .preview(revision))
    let preview = try cachedChart()
    let sleep = RefreshHealthTrends.Series.readings([.init(day: preview.interval.start, value: 24000)])
    model.applyPreview(preview, sleep: sleep, revision: revision)
    #expect(model.phase == .ready(preview))
    #expect(model.sleepDuration == sleep)
    #expect(model.pendingRead == nil)
    #expect(model.synchronized.isEmpty)
    #expect(app.today.refreshID(for: .heartRate) == nil)
    model.apply(.readingMeasurements)
    #expect(model.phase == .ready(preview))
    model.apply(.sleep(nil, durations: []))
    model.apply(.synchronized([], context: context))
    let id = try #require(model.loadID)
    #expect(model.pendingRead == .verified(id))
    #expect(model.phase == .ready(preview))
    await model.load(id: id)
    guard case let .ready(live) = model.phase else {
      Issue.record("Expected the current local projections.")
      return
    }
    #expect(live.series[.heartRate] == .failed)
    #expect(model.sleepDuration == .readings([]))
    #expect(model.pendingRead == nil)
    model.applyPreview(preview, sleep: sleep, revision: revision)
    #expect(model.phase == .ready(live))
    #expect(model.sleepDuration == .readings([]))
  }

  @Test func `a late preview cannot replace live sleep, a committed read, or an invalidated calendar`() throws {
    let app = AppViewModel()
    let model = app.trends
    let revision = app.clock.revision
    let preview = try cachedChart()
    model.apply(.sleepFailed)
    model.applyPreview(preview, sleep: .readings([]), revision: revision)
    #expect(model.sleepDuration == .failed)
    #expect(model.phase == .ready(preview))

    app.clock.reconcile(.init(now: preview.interval.end, calendar: context.calendar))
    #expect(model.pendingRead == .preview(app.clock.revision))
    model.applyPreview(preview, sleep: .readings([]), revision: revision)
    #expect(model.phase == .loading)
    #expect(model.sleepDuration == nil)
    model.apply(.synchronized([.heartRate], context: context))
    model.applyPreview(preview, sleep: .readings([]), revision: app.clock.revision)
    #expect(model.phase == .loading)
    #expect(model.sleepDuration == nil)
    model.apply(.failed)
    model.applyPreview(preview, sleep: .readings([]), revision: app.clock.revision)
    #expect(model.phase == .failed)
  }

  private func cachedChart() throws -> RefreshHealthTrends.Snapshot {
    let history = try #require(ReadDailyHealthTrend(now: context.now, calendar: context.calendar))
    return .init(
      interval: history.interval, calendar: history.calendar,
      series: [.heartRate: .readings([.init(day: history.interval.start, value: 68)])], baselines: [:]
    )
  }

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
    let model = TrendsViewModel(clock: AppClock())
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

    app.trends.apply(.synchronized([], context: context))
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
    let model = TrendsViewModel(clock: AppClock())
    model.apply(.readingMeasurements)
    model.apply(.sleepFailed)
    model.apply(.measurement(.heartRate, .empty))
    #expect(model.loadID == nil)
    model.apply(.synchronized([.heartRate], context: context))
    let loadID = try #require(model.loadID)
    model.apply(.sleep(nil, durations: []))
    #expect(model.loadID == loadID)
    model.apply(.readingMeasurements)
    #expect(model.loadID == nil)
    #expect(model.synchronized.isEmpty)
  }

  @Test func `a deferred trend read uses the synchronized local day and preserves it during revalidation`(
  ) async throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "Asia/Tokyo"))
    let cutoff = try Date("2024-07-31T14:59:59Z", strategy: .iso8601)
    let midnight = try Date("2024-07-31T15:00:00Z", strategy: .iso8601)
    let model = TrendsViewModel(clock: AppClock())
    model.apply(.synchronized([], context: .init(now: cutoff, calendar: calendar)))
    let id = try #require(model.loadID)
    await model.load(id: id)
    guard case let .ready(snapshot) = model.phase else {
      Issue.record("Expected a trend snapshot for the synchronized day.")
      return
    }
    #expect(snapshot.calendar == calendar)
    #expect(snapshot.interval.end == midnight)
    model.apply(.readingMeasurements)
    #expect(model.phase == .ready(snapshot))
    model.calendarDidChange()
    #expect(model.phase == .loading)
  }

  @Test func `a new measurement round ignores an old refresh without clearing ready content`() async throws {
    let model = TrendsViewModel(clock: AppClock())
    model.apply(.readingMeasurements)
    model.apply(.synchronized([], context: context))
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
    let model = TrendsViewModel(clock: AppClock())
    model.apply(.readingMeasurements)
    model.apply(.synchronized([], context: context))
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
