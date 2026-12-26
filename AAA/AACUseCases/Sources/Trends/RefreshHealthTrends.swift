import AAJServices
import AANModels
import Dependencies
import Foundation
import OSLog

public struct RefreshHealthTrends: Sendable {
  public enum Series: Equatable, Sendable {
    case readings([DailyHealthValue])
    case failed
  }

  public struct Baseline: Equatable, Sendable {
    public let range: HealthBaselineRange
    public let window: PersonalHealthBaseline.Window
  }

  public struct Snapshot: Equatable, Sendable {
    public let interval: DateInterval
    public let calendar: Calendar
    public let series: [TodayHealthMetric: Series]
    public let baselines: [TodayHealthMetric: Baseline]
  }

  public enum LoadError: Error { case invalidCalendar, invalidBaseline }

  private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "BeatSense", category: "HealthTrends")
  @Dependency(\.healthMeasurementRepository) private var repository

  public init() {}

  /// Daily aggregates only. The window checks access first and still reconciles the current anchors.
  public func preview(context: HealthDateContext) async -> (snapshot: Snapshot, sleepDuration: Series?)? {
    guard !Task.isCancelled, let history = ReadDailyHealthTrend(now: context.now, calendar: context.calendar) else {
      return nil
    }
    @Dependency(\.sleepSummaryRepository) var sleep
    var durations: Series?
    do {
      durations = try await sleep.previewDurations(in: history.queryInterval, calendar: history.calendar)
        .map(Series.readings)
    } catch {
      guard !Task.isCancelled else {
        return nil
      }
      Self.logger.error("Sleep trend preview failed, code \((error as NSError).code).")
    }

    var series: [TodayHealthMetric: Series] = [:]
    var baselines: [TodayHealthMetric: Baseline] = [:]
    do {
      let trends = try await repository.previewTrends(in: history.queryInterval, calendar: history.calendar)
      for (metric, trend) in trends {
        series[metric] = .readings(trend.readings)
        baselines[metric] = try trend.baseline.map(Baseline.init)
      }
    } catch {
      guard !Task.isCancelled else {
        return nil
      }
      Self.logger.error("Measurement trend preview failed, code \((error as NSError).code).")
    }
    guard !Task.isCancelled, !series.isEmpty || durations != nil else {
      return nil
    }
    let snapshot = Snapshot(
      interval: history.interval,
      calendar: history.calendar,
      series: series,
      baselines: baselines
    )
    return (snapshot, durations)
  }

  /// Use the synchronized window even if the local read starts after midnight.
  public func callAsFunction(
    synchronized metrics: Set<TodayHealthMetric>,
    context: HealthDateContext
  ) async throws -> Snapshot {
    try Task.checkCancellation()
    guard let history = ReadDailyHealthTrend(now: context.now, calendar: context.calendar) else {
      throw LoadError.invalidCalendar
    }

    var series: [TodayHealthMetric: Series] = [:]
    var baselines: [TodayHealthMetric: Baseline] = [:]
    for metric in TodayHealthMetric.allCases {
      try Task.checkCancellation()
      guard metrics.contains(metric) else {
        series[metric] = .failed
        continue
      }
      do {
        let trend = try await read(for: metric, in: history.interval(for: metric), calendar: history.calendar)
        series[metric] = .readings(trend.readings)
        baselines[metric] = trend.baseline
      } catch {
        try Task.checkCancellation()
        let code = (error as NSError).code
        Self.logger.error("Trend read failed for \(metric.rawValue, privacy: .public), code \(code, privacy: .public).")
        series[metric] = .failed
      }
    }
    try Task.checkCancellation()
    return Snapshot(interval: history.interval, calendar: history.calendar, series: series, baselines: baselines)
  }

  /// The Trends tab and Today detail share the same verified projection and local-only retry.
  public func read(
    for metric: TodayHealthMetric, in interval: DateInterval, calendar: Calendar
  ) async throws -> (readings: [DailyHealthValue], baseline: Baseline?) {
    let trend = try await repository.trend(for: metric, in: interval, calendar: calendar)
    try Task.checkCancellation()
    return try (trend.readings, trend.baseline.map(Baseline.init))
  }
}

extension RefreshHealthTrends.Baseline {
  init(_ baseline: PersonalHealthBaseline) throws {
    guard let window = baseline.window else {
      throw RefreshHealthTrends.LoadError.invalidBaseline
    }
    self.init(range: baseline.range, window: window)
  }
}
