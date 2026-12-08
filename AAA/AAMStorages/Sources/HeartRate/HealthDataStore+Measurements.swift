import AANModels
import Foundation

public extension HealthDataStore {
  /// Replaces all heart rate (BPM) or HRV (SDNN in ms) readings ending in [start, end).
  /// Supply the complete result of a successful query. An empty result clears that window.
  func replaceMeasurements(
    _ measurements: [HealthMeasurement],
    for metric: TodayHealthMetric,
    in interval: DateInterval
  ) async throws {
    try validate(metric, in: interval)
    try await open().replaceMeasurements(measurements, for: metric, in: interval)
  }

  /// Returns saved readings ending in [start, end), newest first.
  func measurements(for metric: TodayHealthMetric, in interval: DateInterval) async throws -> [HealthMeasurement] {
    try validate(metric, in: interval)
    return try await open().measurements(for: metric, in: interval)
  }

  private func validate(_ metric: TodayHealthMetric, in interval: DateInterval) throws {
    try Task.checkCancellation()
    guard metric == .heartRate || metric == .heartRateVariability else {
      throw StoreError.unsupportedMetric
    }
    guard interval.start.timeIntervalSinceReferenceDate.isFinite, interval.end.timeIntervalSinceReferenceDate.isFinite,
          interval.duration.isFinite, interval.duration >= 0
    else {
      throw StoreError.invalidInterval
    }
  }
}
