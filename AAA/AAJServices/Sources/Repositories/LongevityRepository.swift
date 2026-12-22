import AAKHealthKit
import AANModels
import Dependencies
import Foundation

/// The six-month window extends beyond verified local history. Read only currently
/// visible records, independently of older-history backfill and without another cache.
public struct LongevityRepository: Sendable {
  @Dependency(\.appleHealthClient) private var appleHealth

  public init() {}

  public func referenceSex() async throws -> FitnessReferenceSex? {
    try await appleHealth.referenceSex()
  }

  public func ageInMonths(asOf date: Date, timeZone: TimeZone) async throws -> Int? {
    try await appleHealth.ageInMonths(asOf: date, timeZone: timeZone)
  }

  public func mainSleeps(in interval: DateInterval, calendar: Calendar) async throws -> [SleepSummary] {
    try await appleHealth.mainSleeps(in: interval, calendar: calendar)
  }

  public func measurements(
    for metric: TodayHealthMetric,
    in interval: DateInterval
  ) async throws -> [HealthMeasurement] {
    guard metric == .restingHeartRate || metric == .vo2Max else {
      throw AppleHealthError.queryFailed
    }
    return try await appleHealth.measurements(for: metric, in: interval)
  }

  public func physicalEffort(in interval: DateInterval) async throws -> [PhysicalEffortSample] {
    try await appleHealth.physicalEffort(in: interval)
  }

  public func observePhysicalEffort(_ consume: @Sendable () async -> Void) async throws {
    try await appleHealth.observePhysicalEffort(consume)
  }
}
