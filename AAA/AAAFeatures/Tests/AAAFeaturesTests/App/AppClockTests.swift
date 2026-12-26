@testable import AAAFeatures
import AACUseCases
import AANModels
import Foundation
import Testing

@MainActor
struct AppClockTests {
  @Test func `capturing a fresh cutoff invalidates stale readings before the caller starts a query`() throws {
    let app = AppViewModel()
    try app.clock.reconcile(context("2001-01-01T00:00:00Z"))
    app.today.apply(.measurement(.heartRate, .empty))
    let oldLoad = app.history.loadID

    let before = Date.now
    let captured = app.clock.captureContext()
    #expect(captured.now >= before && captured.now <= Date.now)
    #expect(app.clock.day == captured.day)
    #expect(app.today.refreshID(for: .heartRate) == nil)
    #expect(app.history.loadID != oldLoad)

    let newLoad = app.history.loadID
    #expect(!app.clock.reconcile(captured))
    #expect(app.history.loadID == newLoad)
  }

  @Test func `explicit reconciliation reports a missed day once without a query or notification`() throws {
    let clock = AppClock()
    try clock.reconcile(context("2001-01-01T00:00:00Z"))
    var changes = 0
    clock.onChange = { changes += 1 }

    #expect(clock.reconcile())
    #expect(!clock.reconcile())
    #expect(changes == 1)
  }

  @Test(.timeLimit(.minutes(1)))
  func `foreground observation samples on registration and after a clock signal`() async throws {
    let clock = AppClock()
    let stale = try context("2001-01-01T00:00:00Z")
    clock.reconcile(stale)
    let (events, continuation) = AsyncStream<Void>.makeStream()
    clock.onChange = { continuation.yield() }
    var changes = events.makeAsyncIterator()
    let observation = Task { await clock.observeChanges() }
    defer {
      observation.cancel()
      continuation.finish()
    }

    _ = await changes.next()
    #expect(clock.day != stale.day)
    clock.reconcile(stale)
    _ = await changes.next()
    NotificationCenter.default.post(Date.SystemClockDidChangeMessage())
    _ = await changes.next()
    #expect(clock.day != stale.day)
    observation.cancel()
    await observation.value
  }

  @Test func `skipping days invalidates all three pages once and rejects stale results in that window`() throws {
    let app = AppViewModel()
    let other = AppViewModel()
    let before = try context("2026-03-01T14:59:59Z")
    let after = try context("2026-03-04T15:00:00Z")
    app.clock.reconcile(before)
    other.clock.reconcile(before)
    let otherLoad = other.history.loadID
    let oldLoad = app.history.loadID
    app.today.apply(.measurement(.heartRateVariability, .empty))
    app.trends.apply(.synchronized([.heartRateVariability], context: before))
    #expect(app.trends.loadID != nil)
    let oldPoints = try #require(app.longevity.pending[.heartPoints])
    app.longevity.applyPreview(.heartPoints(.needsAuthorization), for: .heartPoints, id: oldPoints)
    #expect(app.longevity.heartPoints == .needsAuthorization)

    app.clock.reconcile(after)
    let newLoad = app.history.loadID
    #expect(newLoad != oldLoad)
    #expect(app.clock.day == after.day)
    #expect(app.today.measurement(for: .heartRateVariability) == .loading)
    #expect(app.today.refreshID(for: .heartRateVariability) == nil)
    #expect(app.trends.loadID == nil)
    #expect(app.trends.synchronized.isEmpty)
    let newPoints = try #require(app.longevity.pending[.heartPoints])
    #expect(newPoints != oldPoints)

    app.longevity.apply(.heartPoints(.failed), id: oldPoints)
    app.clock.reconcile(after)
    #expect(app.trends.phase == .loading)
    #expect(app.longevity.heartPoints == nil)
    #expect(app.longevity.pending[.heartPoints] == newPoints)
    #expect(app.history.loadID == newLoad)
    #expect(other.clock.day == before.day)
    #expect(other.history.loadID == otherLoad)
  }

  @Test func `a deferred trend read catches a missed day change before publishing the old projection`() async throws {
    let app = AppViewModel()
    let old = try context("2001-01-01T00:00:00Z")
    app.clock.reconcile(old)
    app.trends.apply(.synchronized([], context: old))
    let id = try #require(app.trends.loadID)
    let load = app.history.loadID
    await app.trends.load(id: id)
    #expect(app.clock.day != old.day)
    #expect(app.history.loadID != load)
    #expect(app.trends.loadID == nil)
    #expect(app.trends.phase == .loading)
  }

  @Test func `opening a detail before the midnight notification invalidates old chart requests`() async throws {
    let app = AppViewModel()
    let old = try context("2001-01-01T00:00:00Z")
    app.clock.reconcile(old)
    let interval = try #require(old.day.interval)
    app.today.apply(.measurement(.heartRate, .empty))
    app.today.apply(.measurement(.vo2Max, .empty))
    let heart = try #require(app.today.refreshID(for: .heartRate))
    let fitness = try #require(app.today.refreshID(for: .vo2Max))

    await #expect(throws: CancellationError.self) {
      try await app.today.readTimeline(for: .heartRate, in: interval, refreshID: heart)
    }
    #expect(app.clock.day != old.day)
    #expect(app.today.refreshID(for: .vo2Max) == nil)
    await #expect(throws: CancellationError.self) {
      try await app.today.readCardioFitness(in: interval, refreshID: fitness)
    }
  }

  @Test func `same day progress preserves the load but rolling back behind the latest sample expires it`() throws {
    let app = AppViewModel()
    let start = try context("2026-05-01T01:00:00Z")
    app.clock.reconcile(start)
    let revision = app.clock.revision
    let load = app.history.loadID
    try app.clock.reconcile(context("2026-05-01T03:00:00Z"))
    #expect(app.clock.revision == revision)
    #expect(app.history.loadID == load)
    try app.clock.reconcile(context("2026-05-01T02:00:00Z"))
    #expect(app.clock.day == start.day)
    #expect(app.clock.revision != revision)
    #expect(app.history.loadID != load)
  }

  @Test func `zone and calendar switches restart day tasks even with identical midnight boundaries`() throws {
    let app = AppViewModel()
    let stamp = "2026-06-10T03:00:00Z"
    let tokyo = try context(stamp)
    app.clock.reconcile(tokyo)
    for next in try [context(stamp, zone: "Asia/Seoul"), context(stamp, zone: "Asia/Seoul", calendar: .japanese)] {
      let revision = app.clock.revision
      let load = app.history.loadID
      app.clock.reconcile(next)
      #expect(app.clock.day.interval == tokyo.day.interval)
      #expect(app.clock.revision != revision)
      #expect(app.history.loadID != load)
    }
  }

  @Test func `a suspended window waits for activation to refresh and catches up without a notification`() throws {
    let app = AppViewModel()
    app.activate()
    app.suspend()
    let load = app.history.loadID
    try app.clock.reconcile(context("2001-01-01T00:00:00Z"))
    #expect(app.history.loadID == load)
    #expect(!app.history.isLoading)
    let before = Date.now
    app.activate()
    let day = try #require(app.clock.day.interval)
    #expect(day.end > before && day.start <= Date.now)
    #expect(app.history.loadID != load)
    #expect(app.history.isLoading)
  }

  @Test(arguments: [("2026-03-08T05:00:00Z", 23), ("2026-11-01T04:00:00Z", 25)])
  func `the next boundary follows local midnight across daylight saving time`(stamp: String, hours: Int) throws {
    let clock = AppClock()
    let midnight = try context(stamp, zone: "America/New_York")
    clock.reconcile(midnight)
    let revision = clock.revision
    let end = midnight.now.addingTimeInterval(Double(hours * 3600))
    #expect(clock.day.interval?.end == end)
    clock.reconcile(.init(now: end - 1, calendar: midnight.calendar))
    #expect(clock.revision == revision)
    clock.reconcile(.init(now: end, calendar: midnight.calendar))
    #expect(clock.revision != revision)
    #expect(clock.day.interval?.start == end)
  }

  private func context(
    _ stamp: String, zone: String = "Asia/Tokyo", calendar identifier: Calendar.Identifier = .gregorian
  ) throws -> HealthDateContext {
    var calendar = Calendar(identifier: identifier)
    calendar.timeZone = try #require(TimeZone(identifier: zone))
    return try HealthDateContext(now: Date(stamp, strategy: .iso8601), calendar: calendar)
  }
}
