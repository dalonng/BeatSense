import AAJServices
import AANModels
import Dependencies
import Foundation

/// Synchronize just this type. Its daily trend and baseline commit with the corresponding anchor.
struct SynchronizeMeasurementHistory: Sendable {
  @Dependency(\.healthMeasurementRepository) private var repository

  func callAsFunction(
    _ metric: TodayHealthMetric, trend: ReadDailyHealthTrend, sleep: SleepSummaryRepository.RecentSleep? = nil
  ) async throws -> HealthMeasurementRepository.SyncTiming {
    try Task.checkCancellation()
    let trace = TodayLoadTrace.current
    let scope = TodayLoadTrace.Scope.measurement(metric)
    let interval = trace?.start(scope, .sync)
    let database = trace.map { _ in HealthMeasurementRepository.ImportTrace() }
    defer {
      interval?.finish()
      if let database {
        trace?.recordDatabase(scope, database.snapshot)
      }
    }
    let timing = try await repository.synchronize(
      metric, in: trend.queryInterval(for: metric), calendar: trend.calendar, sleep: sleep,
      requiresNewestFirst: ReadDailyHealthTrend.requiresNewestFirst(metric), trace: database
    ) { samples in
      trend(metric, from: samples, asleepByWakeDay: sleep?.asleepByWakeDay ?? [:])
    }
    trace?.record(scope, .acquire, timing.acquire)
    trace?.record(scope, .cursor, timing.cursor)
    trace?.record(scope, .healthKit, timing.healthKit)
    trace?.record(scope, .commit, timing.commit)
    return timing
  }
}
