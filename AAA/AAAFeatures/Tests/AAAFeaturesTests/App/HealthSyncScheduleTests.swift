@testable import AAAFeatures
import AACUseCases
import AANModels
import Foundation
import Testing

struct HealthSyncScheduleTests {
  private let metrics = Set(TodayHealthMetric.allCases)
  private var snapshot: TodayHealthSnapshot {
    TodayHealthSnapshot(
      readings: Dictionary(uniqueKeysWithValues: metrics.map { ($0, .empty) }),
      sleep: nil, sleepHeartRate: .init(todayValue: nil, status: .noCurrentReading, window: nil)
    )
  }

  @Test func `cold launches share a rolling hour without moving its cutoff`() throws {
    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let start = try context("2026-01-02T10:50:00Z")
    let first = HealthSyncSchedule.newWindow
    #expect(first.reusingReadings(in: start, snapshot: snapshot, lastSync: defaults.lastHealthSync) == nil)
    defaults.lastHealthSync = start
    let reopened = try #require(UserDefaults(suiteName: suite))
    let saved = try #require(reopened.lastHealthSync)
    #expect(saved == start)
    let acrossHour = try context("2026-01-02T11:10:00Z")
    let second = try #require(HealthSyncSchedule.newWindow.reusingReadings(
      in: acrossHour, snapshot: snapshot, lastSync: saved
    ))
    #expect(second == .preview(start))
    #expect(!second.needsPreview)
    let before = try context("2026-01-02T11:49:59Z")
    #expect(second.reusingReadings(in: before, snapshot: nil, lastSync: saved) != nil)
    let due = try context("2026-01-02T11:50:00Z")
    let third = HealthSyncSchedule.newWindow
    #expect(third.reusingReadings(in: due, snapshot: snapshot, lastSync: saved) == nil)
    #expect(second.reusingReadings(in: due, snapshot: nil, lastSync: acrossHour) == nil)
    defaults.lastHealthSync = nil
    #expect(reopened.lastHealthSync == nil)
  }

  @Test func `local midnight takes priority even when UTC date has not changed`() throws {
    let previous = try context("2026-01-02T14:55:00Z", zone: "Asia/Tokyo")
    let next = try context("2026-01-02T15:00:00Z", zone: "Asia/Tokyo")
    let cold = HealthSyncSchedule.newWindow
    let warm = HealthSyncSchedule.verified(previous)
    #expect(cold.reusingReadings(in: next, snapshot: snapshot, lastSync: previous) == nil)
    #expect(warm.reusingReadings(in: next, snapshot: nil, lastSync: previous) == nil)
  }

  @Test func `clock rollback or a changed calendar or time zone always revalidates`() throws {
    let start = try context("2026-01-02T10:50:00Z")
    for current in try [
      context("2026-01-02T10:49:59Z"),
      context("2026-01-02T10:51:00Z", zone: "Europe/London"),
      context("2026-01-02T10:51:00Z", calendar: .iso8601),
    ] {
      let schedule = HealthSyncSchedule.newWindow
      #expect(schedule.reusingReadings(in: current, snapshot: snapshot, lastSync: start) == nil)
    }
  }

  @Test func `a missing or incomplete preview cannot leave cards waiting indefinitely`() throws {
    let start = try context("2026-01-02T10:50:00Z")
    let schedule = HealthSyncSchedule.newWindow
    let missingCard = TodayHealthSnapshot(readings: [:], sleep: nil, sleepHeartRate: snapshot.sleepHeartRate)
    let noAssessment = TodayHealthSnapshot(readings: snapshot.readings, sleep: nil)
    for preview in [nil, missingCard, noAssessment] {
      #expect(schedule.reusingReadings(in: start, snapshot: preview, lastSync: start) == nil)
    }
    let required = HealthSyncSchedule.required
    #expect(required.reusingReadings(in: start, snapshot: snapshot, lastSync: start) == nil)
    let warm = HealthSyncSchedule.verified(start)
    #expect(warm.reusingReadings(in: start, snapshot: nil, lastSync: start) != nil)
    #expect(warm.reusingReadings(in: start, snapshot: nil, lastSync: nil) == nil)
  }

  @Test func `only a complete sync advances the window and notifications keep the original cutoff`() throws {
    let start = try context("2026-01-02T10:50:00Z")
    let next = try context("2026-01-02T11:20:00Z")
    let fresh = HealthSyncSchedule.newWindow
    #expect(fresh.afterSync(.automatic, context: start, snapshot: nil) == .required)
    let verified = fresh.afterSync(.automatic, context: start, snapshot: snapshot)
    #expect(verified == .verified(start))
    #expect(verified.afterSync(.changes([.sleep]), context: next, snapshot: snapshot) == .verified(start))
    var readings = snapshot.readings
    readings[.heartRate] = .failed
    let failed = TodayHealthSnapshot(readings: readings, sleep: nil, sleepHeartRate: snapshot.sleepHeartRate)
    #expect(verified.afterSync(.automatic, context: next, snapshot: failed) == .required)
    let sleepFailed = TodayHealthSnapshot(readings: snapshot.readings, sleep: nil)
    #expect(verified.afterSync(.automatic, context: next, snapshot: sleepFailed) == .required)
  }

  @Test func `registration after a skipped refresh absorbs the baseline but keeps the next delivery`() {
    var filter = HealthChangeDeliveryFilter()
    filter.beginRefresh(for: .automatic)
    filter.reuseReadings()
    filter.endRefresh()
    filter.beginObservation()
    #expect(filter.actionableChanges(from: [.sleep], canObserve: true).isEmpty)
    #expect(filter.actionableChanges(from: [.sleep], canObserve: true) == [.sleep])
  }

  @Test @MainActor
  func `a preview settles empty cards without granting chart access and history is requested only once`() {
    let app = AppViewModel()
    let history = app.history
    let now = app.clock.captureContext()
    #expect(history.resumeIfRecent(in: now, snapshot: snapshot, lastSync: now))
    app.today.apply(.snapshot(snapshot))
    #expect(history.canObserveHealthChanges)
    #expect(app.today.phase == .ready)
    #expect(app.today.sleepState == .empty)
    #expect(app.today.sleepHeartRateMeasurement != .loading)
    #expect(app.today.refreshID(for: .heartRate) == nil)
    #expect(app.trends.synchronized.isEmpty)
    let initial = history.loadID
    history.requireHistory()
    let requested = history.loadID
    #expect(initial != requested)
    #expect(history.isLoading)
    #expect(!history.isPreviewOnly)
    history.requireHistory()
    #expect(history.loadID == requested)
    #expect(!history.resumeIfRecent(in: now, snapshot: snapshot, lastSync: now))
  }

  @Test @MainActor
  func `a pending change or window invalidation prevents activation from skipping the next read`() {
    let history = HealthRefreshCoordinator(clock: AppClock())
    let now = history.clock.captureContext()
    #expect(history.resumeIfRecent(in: now, snapshot: snapshot, lastSync: now))
    history.receiveHealthChange([.sleep])
    #expect(history.healthChangeID != nil)
    history.suspend()
    history.revalidate()
    #expect(!history.resumeIfRecent(in: now, snapshot: snapshot, lastSync: now))

    let app = AppViewModel()
    let cutoff = app.clock.captureContext()
    #expect(app.history.resumeIfRecent(in: cutoff, snapshot: snapshot, lastSync: cutoff))
    app.clock.reconcile(.init(now: cutoff.now + 120, calendar: cutoff.calendar))
    app.clock.reconcile(.init(now: cutoff.now + 60, calendar: cutoff.calendar))
    #expect(!app.history.resumeIfRecent(in: cutoff, snapshot: snapshot, lastSync: cutoff))
  }

  private func context(
    _ stamp: String, zone: String = "UTC", calendar identifier: Calendar.Identifier = .gregorian
  ) throws -> HealthDateContext {
    var calendar = Calendar(identifier: identifier)
    calendar.timeZone = try #require(TimeZone(identifier: zone))
    return try HealthDateContext(now: Date(stamp, strategy: .iso8601), calendar: calendar)
  }
}
