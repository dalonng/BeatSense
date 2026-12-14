import AAKHealthKit
import AAMStorages
import AANModels
import Dependencies
import Foundation

/// Serializes overlapping windows for the same metric while allowing different metrics to refresh independently.
public actor HealthMeasurementRepository {
  @Dependency(\.appleHealthClient) private var appleHealth
  private let store: HealthMeasurementStore
  private var waiting: [TodayHealthMetric: [CheckedContinuation<Void, Never>]] = [:]
  private var verified: [TodayHealthMetric: (window: DateInterval, timeZone: TimeZone)] = [:]

  public init(store: HealthMeasurementStore = .shared) {
    self.store = store
  }

  /// HealthKit reads are serialized per metric, including the cursor read and its atomic commit.
  public func synchronize(
    _ metric: TodayHealthMetric,
    in interval: DateInterval,
    calendar: Calendar,
    project: @Sendable ([HealthMeasurement]) -> HealthTrend
  ) async throws {
    try Task.checkCancellation()
    guard interval.start.timeIntervalSinceReferenceDate.isFinite,
          interval.end.timeIntervalSinceReferenceDate.isFinite, interval.duration.isFinite, interval.duration > 0
    else {
      throw AppleHealthError.queryFailed
    }
    await acquire(metric)
    defer { release(metric) }
    try Task.checkCancellation()
    let cursor = try await store.cursor(for: metric)
    let changes = try await appleHealth.measurementChanges(for: metric, in: interval, since: cursor)
    try Task.checkCancellation()
    try await store.apply(changes, for: metric, in: interval, timeZone: calendar.timeZone, project: project)
    verified[metric] = (interval, calendar.timeZone)
  }

  /// The chart reads the persisted projection only after this session has checked its visibility.
  public func trend(
    for metric: TodayHealthMetric,
    in interval: DateInterval,
    calendar: Calendar
  ) async throws -> HealthTrend {
    try Task.checkCancellation()
    guard let previous = verified[metric], previous.timeZone == calendar.timeZone,
          previous.window.start == interval.start,
          previous.window.end >= interval.start, previous.window.end < interval.end
    else {
      throw AppleHealthError.queryFailed
    }
    return try await store.trend(for: metric)
  }

  /// The detail chart may only read the part of the day verified by a successful foreground refresh.
  public func measurements(
    for metric: TodayHealthMetric,
    in interval: DateInterval
  ) async throws -> [HealthMeasurement] {
    try Task.checkCancellation()
    guard let window = verified[metric]?.window.intersection(with: interval), window.duration > 0 else {
      return []
    }
    return try await store.measurements(for: metric, in: window)
  }

  /// An actor alone permits another refresh to enter while HealthKit is suspended. Transfer ownership in FIFO order.
  private func acquire(_ metric: TodayHealthMetric) async {
    guard waiting[metric] != nil else {
      waiting[metric] = []
      return
    }
    await withCheckedContinuation { continuation in
      waiting[metric, default: []].append(continuation)
    }
  }

  private func release(_ metric: TodayHealthMetric) {
    guard waiting[metric]?.isEmpty == false else {
      waiting[metric] = nil
      return
    }
    waiting[metric]?.removeFirst().resume()
  }
}

private enum HealthMeasurementRepositoryKey: DependencyKey {
  static let liveValue = HealthMeasurementRepository()
}

public extension DependencyValues {
  var healthMeasurementRepository: HealthMeasurementRepository {
    get { self[HealthMeasurementRepositoryKey.self] }
    set { self[HealthMeasurementRepositoryKey.self] = newValue }
  }
}
