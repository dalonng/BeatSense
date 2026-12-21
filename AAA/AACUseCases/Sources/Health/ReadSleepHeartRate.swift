import AAJServices
import AANModels
import AARFoundation
import Dependencies
import Foundation

/// One projection for both tabs. Sleep heart rate has no independent HealthKit type or anchor.
public enum SleepHeartRate: Equatable, Sendable {
  case loading
  case needsAuthorization
  case failed
  case ready(assessment: TodayBaselineAssessment, readings: [DailyHealthValue], baseline: RefreshHealthTrends.Baseline?)
}

struct ReadSleepHeartRate: Sendable {
  private let history: ReadDailyHealthTrend
  private let asleepByWakeDay: [Date: [DateInterval]]

  init(history: ReadDailyHealthTrend, asleepByWakeDay: [Date: [DateInterval]]) {
    self.history = history
    self.asleepByWakeDay = asleepByWakeDay.filter { history.interval.halfOpenRange.contains($0.key) }
  }

  /// The first wake date can include readings before midnight. The store's end bound is exclusive,
  /// so include recordings ending exactly at wake-up, up to the verified sync cutoff.
  var queryInterval: DateInterval? {
    guard let start = asleepByWakeDay.values.compactMap(\.first?.start).min(),
          let wake = asleepByWakeDay.values.compactMap(\.last?.end).max(),
          start < history.queryInterval.end
    else {
      return nil
    }
    let end = Date(timeIntervalSinceReferenceDate: wake.timeIntervalSinceReferenceDate.nextUp)
    return DateInterval(start: start, end: min(end, history.queryInterval.end))
  }

  @concurrent func callAsFunction(heartRevision: UUID) async throws -> SleepHeartRate {
    try Task.checkCancellation()
    guard let queryInterval else {
      return try project([])
    }
    @Dependency(\.healthMeasurementRepository) var repository
    let samples = try await repository.sleepHeartRateMeasurements(in: queryInterval, revision: heartRevision)
    try Task.checkCancellation()
    return try project(samples)
  }

  /// The heart rate repository supplies newest-first samples. Only wake-day medians leave this use case.
  func project(_ measurements: [HealthMeasurement]) throws -> SleepHeartRate {
    guard let calculate = CalculateTodayPersonalBaseline(
      recentInterval: history.queryInterval,
      calendar: history.calendar
    )
    else {
      throw RefreshHealthTrends.LoadError.invalidCalendar
    }
    let samples = measurements.map { $0.sourced(HeartRateSample(beatsPerMinute: $0.value, date: $0.endDate)) }
    let result = calculate.sleepHeartRate(samples, asleepByWakeDay: asleepByWakeDay)
    let readings = result.dailyValues.sorted { $0.key < $1.key }.map { DailyHealthValue(day: $0.key, value: $0.value) }
    return try .ready(assessment: result.assessment, readings: readings, baseline: result.baseline.map {
      try RefreshHealthTrends.Baseline($0)
    })
  }
}
