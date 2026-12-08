import AAMStorages
import AANModels
import Dependencies
import Foundation

public actor TodayRepository {
  private let appleHealth: AppleHealthClient
  private let sleepStore: SleepSummaryStore
  private var pendingRefresh: Task<SleepSummary?, any Error>?

  public init(appleHealth: AppleHealthClient = .shared, sleepStore: SleepSummaryStore = SleepSummaryStore()) {
    self.appleHealth = appleHealth
    self.sleepStore = sleepStore
  }

  /// Returns the visible main sleep ending today after its local wake-day summary has been saved.
  public func sleepSummary(now: Date = .now, calendar: Calendar = .current) async throws -> SleepSummary? {
    // Across windows a slower query could otherwise overwrite a more recent correction for the same wake day.
    let previous = pendingRefresh
    let refresh = Task {
      // Each caller receives its own result, including any error.
      _ = await previous?.result
      return try await readAndSaveSleep(now: now, calendar: calendar)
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

private extension TodayRepository {
  func readAndSaveSleep(now: Date, calendar: Calendar) async throws -> SleepSummary? {
    let todayStart = calendar.startOfDay(for: now)
    let yesterdayStart = calendar.startOfDay(for: todayStart.addingTimeInterval(-1))
    let interval = DateInterval(start: yesterdayStart, end: now)
    let samples = try await appleHealth.sleepSamples(in: interval)
    guard let summary = MainSleepSession.summary(from: samples, in: interval, wakingSince: todayStart) else {
      return nil
    }
    try await sleepStore.save(summary, timeZone: calendar.timeZone)
    return summary
  }
}

private enum TodayRepositoryKey: DependencyKey {
  static let liveValue = TodayRepository()
}

public extension DependencyValues {
  var todayRepository: TodayRepository {
    get { self[TodayRepositoryKey.self] }
    set { self[TodayRepositoryKey.self] = newValue }
  }
}
