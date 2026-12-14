import AAKHealthKit
import AAMStorages
import AANModels
import Dependencies
import Foundation

public actor SleepSummaryRepository {
  @Dependency(\.appleHealthClient) private var appleHealth
  private let store: SleepSummaryStore
  private var pendingRefresh: Task<SleepSession?, any Error>?

  public init(store: SleepSummaryStore = .shared) {
    self.store = store
  }

  /// Returns the main sleep ending today, saving only its summary.
  public func today(now: Date = .now, calendar: Calendar = .current) async throws -> SleepSession? {
    try await readAndSave(.today, now: now, calendar: calendar)
  }

  /// Advance the history anchor even when the user has fewer than 90 nights.
  public func synchronizeHistory(now: Date = .now, calendar: Calendar = .current) async throws {
    _ = try await readAndSave(.history, now: now, calendar: calendar)
  }
}

private extension SleepSummaryRepository {
  enum Scope { case today, history }

  func scheduleBackfill(before cutoff: Date, calendar: Calendar) async {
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

  func readAndSave(_ scope: Scope, now: Date, calendar: Calendar) async throws -> SleepSession? {
    try Task.checkCancellation()
    guard now.timeIntervalSinceReferenceDate.isFinite else {
      throw AppleHealthError.queryFailed
    }
    // Across windows a slower query could otherwise overwrite a more recent correction for the same wake day.
    let previous = pendingRefresh
    let refresh = Task<SleepSession?, any Error> {
      // Each caller receives its own result, including any error.
      _ = await previous?.result
      try Task.checkCancellation()
      if scope == .history {
        guard let history = HealthHistory.interval(through: now, calendar: calendar) else {
          throw AppleHealthError.queryFailed
        }
        let previousCursor = try await store.cursor()
        let changes = try await appleHealth.sleepChanges(in: history, calendar: calendar, since: previousCursor)
        if !changes.batches.isEmpty || changes.cursor != previousCursor {
          try await store.apply(changes, timeZone: calendar.timeZone)
        }
        try Task.checkCancellation()
        await scheduleBackfill(before: history.start, calendar: calendar)
        return nil
      }
      let firstDay = calendar.startOfDay(for: now)
      let sessions = try await appleHealth.sleepSessions(wakingSince: firstDay, now: now, calendar: calendar)
      try Task.checkCancellation()
      try await store.replace(
        sessions.map(\.summary),
        from: firstDay,
        through: now,
        timeZone: calendar.timeZone
      )
      return sessions.first
    }
    pendingRefresh = refresh
    defer {
      if pendingRefresh == refresh {
        pendingRefresh = nil
      }
    }
    return try await withTaskCancellationHandler {
      try await refresh.value
    } onCancel: {
      refresh.cancel()
    }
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
