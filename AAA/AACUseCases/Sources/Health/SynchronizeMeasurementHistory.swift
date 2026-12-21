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
    #if AABDEVELOP
      let start = ContinuousClock.now
      let trace = TodayLoadTrace.current
      let scope = TodayLoadTrace.Scope.measurement(metric)
      defer { trace?.record(scope, .sync, start.duration(to: .now)) }
    #endif
    let timing = try await repository.synchronize(
      metric, in: trend.queryInterval, calendar: trend.calendar, sleep: sleep
    ) { samples in
      trend(metric, from: samples, asleepByWakeDay: sleep?.asleepByWakeDay ?? [:])
    }
    #if AABDEVELOP
      trace?.record(scope, .acquire, timing.acquire)
      trace?.record(scope, .cursor, timing.cursor)
      trace?.record(scope, .healthKit, timing.healthKit)
      trace?.record(scope, .commit, timing.commit)
    #endif
    return timing
  }
}
