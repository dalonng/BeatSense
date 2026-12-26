import AAKHealthKit
import AAMStorages
import AANModels
import AARFoundation
import Dependencies
import Foundation

public actor SleepSummaryRepository {
  /// Kept in memory only. An empty delta on cold launch still needs the last 30 main sleeps.
  public struct RecentSleep: Sendable {
    public private(set) var asleepByWakeDay: [Date: [DateInterval]] = [:]
    public private(set) var revision = UUID()
    private var calendar: Calendar?
    private var cutoff: Date?

    func requiredDays(in window: DateInterval, calendar: Calendar) -> Set<Date> {
      if let cutoff, self.calendar == calendar, window.end >= cutoff {
        return []
      }
      var days: Set<Date> = []
      var day = calendar.startOfDay(for: window.end)
      while day >= window.start {
        days.insert(day)
        day = calendar.startOfDay(for: day.addingTimeInterval(-1))
      }
      return days
    }

    mutating func reconcile(_ batches: [SleepHistoryChanges.Batch], in window: DateInterval, calendar: Calendar) {
      var updated = self.calendar == calendar ? asleepByWakeDay.filter { window.contains($0.key) } : [:]
      for batch in batches {
        updated = updated.filter { !batch.wakeDays.contains($0.key) }
        for (day, intervals) in batch.asleepByWakeDay where batch.wakeDays.contains(day) && window.contains(day) {
          updated[day] = intervals
        }
      }
      if updated != asleepByWakeDay || self.calendar != calendar {
        asleepByWakeDay = updated
        revision = UUID()
      }
      self.calendar = calendar
      cutoff = window.end
    }
  }

  public struct SyncTiming: Sendable {
    public let recentSleep: RecentSleep
    public let cursor: Duration
    public let healthKit: Duration
    public let commit: Duration
  }

  private static let performance = AppLogging.logger(category: "TodayPerformance")
  @Dependency(\.appleHealthClient) private var appleHealth
  private let store: SleepSummaryStore
  private let sync = HealthSyncQueue<SyncTiming>()
  private var recentSleep = RecentSleep()

  public init(store: SleepSummaryStore = .shared) {
    self.store = store
  }

  public var recentSleepRevision: UUID {
    recentSleep.revision
  }

  public func storageSummary() async throws -> SleepStorageSummary {
    try await store.storageSummary()
  }

  /// Preview wake-day totals without restoring or verifying the intervals used by HRV and sleep heart rate.
  public func previewDurations(in interval: DateInterval, calendar: Calendar) async throws -> [DailyHealthValue]? {
    try await store.previewDurations(in: interval, calendar: calendar)
  }

  /// Used only for the current sleep recommendation. No part of the profile enters the sleep store.
  public func ageInMonths(asOf date: Date, timeZone: TimeZone) async throws -> Int? {
    try await appleHealth.ageInMonths(asOf: date, timeZone: timeZone)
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
    guard let first = HealthHistory.trendStart(at: history.end, calendar: calendar) else {
      throw AppleHealthError.queryFailed
    }
    let window = DateInterval(start: first, end: history.end)
    var required: Set<Date> = []
    if previous != nil {
      required = recentSleep.requiredDays(in: window, calendar: calendar)
      if required.isEmpty,
         try await store.needsSession(forWakeDayContaining: history.end, timeZone: calendar.timeZone)
      {
        required.insert(calendar.startOfDay(for: history.end))
      }
    }
    let cursorLoaded = ContinuousClock.now
    let changes = try await appleHealth.sleepChanges(
      in: history, calendar: calendar, since: previous, refreshWakeDays: required
    )
    let hkLoaded = ContinuousClock.now
    try Task.checkCancellation()
    let newDay = previous.map { !calendar.isDate($0.query.window.end, inSameDayAs: history.end) } ?? true
    if newDay || previous?.timeZone != calendar.timeZone || !changes.batches.isEmpty || changes.cursor != previous {
      try await store.apply(changes, timeZone: calendar.timeZone, today: history.end)
    }
    // Only publish coverage after the corresponding summary and anchor have committed.
    recentSleep.reconcile(changes.batches, in: window, calendar: calendar)
    let timing = SyncTiming(
      recentSleep: recentSleep,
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
