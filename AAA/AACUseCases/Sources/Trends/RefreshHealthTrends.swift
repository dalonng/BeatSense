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

  /// Read only the metrics whose current foreground synchronization succeeded.
  public func callAsFunction(synchronized metrics: Set<TodayHealthMetric>) async throws -> Snapshot {
    try Task.checkCancellation()
    guard let history = ReadDailyHealthTrend(now: .now, calendar: .current) else {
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
        let trend = try await repository.trend(for: metric, in: history.interval, calendar: history.calendar)
        series[metric] = .readings(trend.readings)
        if let baseline = trend.baseline {
          baselines[metric] = try Baseline(baseline)
        }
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
}

extension RefreshHealthTrends.Baseline {
  init(_ baseline: PersonalHealthBaseline) throws {
    guard let window = baseline.window else {
      throw RefreshHealthTrends.LoadError.invalidBaseline
    }
    self.init(range: baseline.range, window: window)
  }
}
