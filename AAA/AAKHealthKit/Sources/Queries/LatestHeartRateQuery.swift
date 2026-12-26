import AANModels
import Foundation
import HealthKit

public enum HeartRateReadError: Error {
  case healthDataUnavailable
  case invalidMeasurement
}

public struct LatestHeartRateQuery: Sendable {
  private static let beatsPerMinute = TodayHealthMetric.heartRate.healthKitUnit

  public init() {}

  /// Returns the most recent visible heart rate across all sources, or nil when none is visible.
  public func result(for store: HKHealthStore) async throws -> HeartRateSample? {
    guard !Task.isCancelled else {
      throw CancellationError()
    }
    guard HKHealthStore.isHealthDataAvailable() else {
      throw HeartRateReadError.healthDataUnavailable
    }
    let query = HKStatisticsQueryDescriptor(
      predicate: .quantitySample(type: HealthKitTypes.heartRate),
      options: .mostRecent
    )
    let statistics: HKStatistics?
    do {
      HealthKitRequest.record(.latestHeartRate, target: .heartRate)
      statistics = try await query.result(for: store)
    } catch where Task.isCancelled {
      throw CancellationError()
    } catch let error as HKError where error.code == .errorNoData {
      return nil
    }
    return try Self.sample(
      quantity: statistics?.mostRecentQuantity(),
      interval: statistics?.mostRecentQuantityDateInterval()
    )
  }

  static func sample(quantity: HKQuantity?, interval: DateInterval?) throws -> HeartRateSample? {
    guard quantity != nil || interval != nil else {
      return nil
    }
    guard let quantity, let interval, quantity.is(compatibleWith: beatsPerMinute),
          interval.end.timeIntervalSinceReferenceDate.isFinite
    else {
      throw HeartRateReadError.invalidMeasurement
    }
    let value = quantity.doubleValue(for: beatsPerMinute)
    guard TodayHealthMetric.heartRate.isValidMeasurementValue(value) else {
      throw HeartRateReadError.invalidMeasurement
    }
    return HeartRateSample(beatsPerMinute: value, date: interval.end)
  }
}
