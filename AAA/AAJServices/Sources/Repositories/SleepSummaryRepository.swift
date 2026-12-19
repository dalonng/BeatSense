import AAKHealthKit
import AAMStorages
import AANModels
import AARFoundation
import Dependencies
import Foundation

public actor SleepSummaryRepository {
  public struct SyncTiming: Sendable {
    public let cursor: Duration
    public let healthKit: Duration
    public let commit: Duration
  }

  private static let performance = AppLogging.logger(category: "TodayPerformance")
  @Dependency(\.appleHealthClient) private var appleHealth
  private let store: SleepSummaryStore
  private let sync = HealthSyncQueue<SyncTiming>()

  public init(store: SleepSummaryStore = .shared) {
    self.store = store
  }

  public func storageSummary() async throws -> SleepStorageSummary {
    try await store.storageSummary()
  }

  /// Both the card and the stage chart consume the same committed session.
  public func today(now: Date = .now, calendar: Calendar = .current) async throws -> SleepSession? {
    try Task.checkCancellation()
    guard now.timeIntervalSinceReferenceDate.isFinite else {
      throw AppleHealthError.queryFailed
    }
    return try await store.session(forWakeDayContaining: now, timeZone: calendar.timeZone)
  }

  @discardableResult
  public func synchronizeHistory(now: Date = .now, calendar: Calendar = .current) async throws -> SyncTiming {
    try Task.checkCancellation()
    guard let history = HealthHistory.interval(through: now, calendar: calendar) else {
      throw AppleHealthError.queryFailed
    }
    return try await sync.run(.sleep, at: now, calendar: calendar) {
      try await self.syncHistory(history, calendar: calendar)
    }
  }

  private func syncHistory(_ history: DateInterval, calendar: Calendar) async throws -> SyncTiming {
    let start = ContinuousClock.now
    let previous = try await store.cursor()
    // A V6 cursor may already cover today but have only a summary. Repair that day
    // in the same reconciliation without invalidating a successful 90-day import.
    let needsSession = if previous != nil {
      try await store.needsSession(forWakeDayContaining: history.end, timeZone: calendar.timeZone)
    } else {
      false
    }
    let cursorLoaded = ContinuousClock.now
    let changes = try await appleHealth.sleepChanges(
      in: history, calendar: calendar, since: previous, refreshToday: needsSession
    )
    let hkLoaded = ContinuousClock.now
    try Task.checkCancellation()
    let newDay = previous.map { !calendar.isDate($0.query.window.end, inSameDayAs: history.end) } ?? true
    if newDay || previous?.timeZone != calendar.timeZone || !changes.batches.isEmpty || changes.cursor != previous {
      try await store.apply(changes, timeZone: calendar.timeZone, today: history.end)
    }
    let timing = SyncTiming(
      cursor: start.duration(to: cursorLoaded), healthKit: cursorLoaded.duration(to: hkLoaded),
      commit: hkLoaded.duration(to: .now)
    )
    Self.performance.info("""
    SleepSync scope=history cursorMs=\(timing.cursor.logMilliseconds) \
    hkMs=\(timing.healthKit.logMilliseconds) commitMs=\(timing.commit.logMilliseconds)
    """)
    try Task.checkCancellation()
    await scheduleBackfill(before: history.start, calendar: calendar)
    return timing
  }

  private func scheduleBackfill(before cutoff: Date, calendar: Calendar) async {
    await HealthHistoryBackfill.shared.schedule(.init(type: .sleep) { [appleHealth, store] allowRestart in
      let previous = try await store.cursor(scope: .older)
      guard let page = try await appleHealth.olderSleep(
        before: cutoff, calendar: calendar, since: previous, allowRestart: allowRestart
      ) else {
        return false
      }
      try Task.checkCancellation()
      try await store.apply(page.changes, timeZone: calendar.timeZone, scope: .older)
      return page.hasMore
    })
  }
}

private enum SleepSummaryRepositoryKey: DependencyKey {
  static let liveValue = SleepSummaryRepository()
}

public extension DependencyValues {
  var sleepSummaryRepository: SleepSummaryRepository {
    get { self[SleepSummaryRepositoryKey.self] }
    set { self[SleepSummaryRepositoryKey.self] = newValue }
  }
}
