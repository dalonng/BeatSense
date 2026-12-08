import AAKHealthKit
import AANModels
import Dependencies
import Foundation
import OSLog

public struct RefreshHealthTrends: Sendable {
  public enum Series: Equatable, Sendable {
    case readings([DailyHealthValue])
    case failed
  }

  public struct Snapshot: Equatable, Sendable {
    public let interval: DateInterval
    public let calendar: Calendar
    public let series: [TodayHealthMetric: Series]
    public let baselines: [TodayHealthMetric: HealthBaselineRange]
  }

  public enum LoadError: Error, Equatable, Sendable {
    case needsAuthorization
    case unavailable
    case restricted
    case failed
  }

  private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "BeatSense", category: "HealthTrends")
  @Dependency(\.appleHealthClient) private var appleHealth
  private let prepareRead = PrepareHealthRead()

  public init() {}

  public func callAsFunction(requestAuthorization: Bool = false) async throws -> Snapshot {
    try await checkReadAccess(requestAuthorization: requestAuthorization)
    try Task.checkCancellation()
    guard let projection = ReadDailyHealthTrend(now: .now, calendar: .current) else {
      throw LoadError.failed
    }
    return try await withThrowingTaskGroup(of: (TodayHealthMetric, ReadDailyHealthTrend.Result?).self) { group in
      for metric in TodayHealthMetric.allCases {
        group.addTask {
          do {
            let measurements = try await appleHealth.measurements(for: metric, in: projection.queryInterval)
            try Task.checkCancellation()
            return (metric, projection(metric, from: measurements))
          } catch {
            try Task.checkCancellation()
            let code = (error as NSError).code
            Self.logger
              .error("Trend read failed for \(metric.rawValue, privacy: .public), code \(code, privacy: .public).")
            return (metric, nil)
          }
        }
      }
      var series: [TodayHealthMetric: Series] = [:]
      var baselines: [TodayHealthMetric: HealthBaselineRange] = [:]
      for try await (metric, result) in group {
        try Task.checkCancellation()
        series[metric] = result.map { .readings($0.readings) } ?? .failed
        baselines[metric] = result?.baseline
      }
      return Snapshot(
        interval: projection.interval,
        calendar: projection.calendar,
        series: series,
        baselines: baselines
      )
    }
  }

  private func checkReadAccess(requestAuthorization: Bool) async throws {
    let status = await prepareRead(requesting: requestAuthorization ? .measurements : nil)
    switch status {
    case .ready: break
    case .needsAuthorization: throw LoadError.needsAuthorization
    case .unavailable: throw LoadError.unavailable
    case .restricted: throw LoadError.restricted
    case .failed: throw LoadError.failed
    case .cancelled: throw CancellationError()
    }
  }
}
