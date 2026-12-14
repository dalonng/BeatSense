import AAKHealthKit
import AAMStorages
import AANModels
import Dependencies
import Foundation

public actor SleepSummaryRepository {
  private static let historyDays = 30
  @Dependency(\.appleHealthClient) private var appleHealth
  private let healthDataStore: HealthDataStore
  private var pendingRefresh: Task<[SleepSession], any Error>?

  public init(healthDataStore: HealthDataStore = HealthDataStore()) {
    self.healthDataStore = healthDataStore
  }

  /// Returns the main sleep ending today, saving only its summary.
  public func today(now: Date = .now, calendar: Calendar = .current) async throws -> SleepSession? {
    try await readAndSave(wakeDays: 1, now: now, calendar: calendar).first
  }

  /// Checks whether at least 30 distinct wake days have a summary on this device.
  public func hasThirtyDaysOfSleepHistory() async throws -> Bool {
    try await healthDataStore.sleepSummaryCount() >= Self.historyDays
  }

  /// Reads and saves the last 30 local wake dates, returning visible summaries oldest first.
  public func last30Days(now: Date = .now, calendar: Calendar = .current) async throws -> [SleepSummary] {
    try await readAndSave(wakeDays: Self.historyDays, now: now, calendar: calendar).map(\.summary)
  }
}

private extension SleepSummaryRepository {
  func readAndSave(wakeDays: Int, now: Date, calendar: Calendar) async throws -> [SleepSession] {
    try Task.checkCancellation()
    guard now.timeIntervalSinceReferenceDate.isFinite,
          let firstDay = calendar.date(byAdding: .day, value: 1 - wakeDays, to: calendar.startOfDay(for: now))
    else {
      throw AppleHealthError.queryFailed
    }
    // Across windows a slower query could otherwise overwrite a more recent correction for the same wake day.
    let previous = pendingRefresh
    let refresh = Task {
      // Each caller receives its own result, including any error.
      _ = await previous?.result
      try Task.checkCancellation()
      let sessions = try await appleHealth.sleepSessions(wakingSince: firstDay, now: now, calendar: calendar)
      try Task.checkCancellation()
      try await healthDataStore.replaceSummaries(
        sessions.map(\.summary),
        from: firstDay,
        through: now,
        timeZone: calendar.timeZone
      )
      return sessions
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
