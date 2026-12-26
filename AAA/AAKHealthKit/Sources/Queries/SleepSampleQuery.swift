import AANModels
import Foundation
import HealthKit

/// Reads visible sleep and wake intervals that overlap a time window.
public struct SleepSampleQuery: Sendable {
  private let interval: DateInterval

  /// The window must have finite endpoints and a positive, finite duration.
  public init(in interval: DateInterval) throws {
    guard interval.start.timeIntervalSinceReferenceDate.isFinite, interval.duration.isFinite,
          interval.duration > 0, interval.end.timeIntervalSinceReferenceDate.isFinite
    else {
      throw HKError(.errorInvalidArgument)
    }
    self.interval = interval
  }

  /// Preserves the original endpoints of each visible interval, including overlaps across sources.
  /// Returns an empty array when no sleep or wake samples are visible.
  public func result(for store: HKHealthStore) async throws -> [SleepSample] {
    guard !Task.isCancelled else {
      throw CancellationError()
    }
    guard HKHealthStore.isHealthDataAvailable() else {
      throw HKError(.errorHealthDataUnavailable)
    }
    let predicate = HKQuery.predicateForSamples(withStart: interval.start, end: interval.end)
    let query = HKSampleQueryDescriptor(
      predicates: [.categorySample(type: HealthKitTypes.sleepAnalysis, predicate: predicate)],
      sortDescriptors: []
    )
    let samples: [HKCategorySample]
    do {
      HealthKitRequest.record(.samples, target: .sleep)
      samples = try await query.result(for: store)
    } catch where Task.isCancelled {
      throw CancellationError()
    } catch let error as HKError where error.code == .errorNoData {
      return []
    }
    return samples.compactMap(sample(from:))
  }

  func sample(from sample: HKCategorySample) -> SleepSample? {
    let start = sample.startDate
    let end = sample.endDate
    guard let value = HKCategoryValueSleepAnalysis(rawValue: sample.value),
          start.timeIntervalSinceReferenceDate.isFinite, end.timeIntervalSinceReferenceDate.isFinite,
          start < end, start < interval.end, end > interval.start
    else {
      return nil
    }
    let state: SleepSample.State
    switch value {
    case .asleepCore: state = .core
    case .asleepDeep: state = .deep
    case .asleepREM: state = .rem
    case .asleepUnspecified: state = .asleep
    case .awake: state = .awake
    case .inBed: return nil
    @unknown default:
      guard HKCategoryValueSleepAnalysis.allAsleepValues.contains(value) else {
        return nil
      }
      state = .asleep
    }
    return SleepSample(interval: DateInterval(start: start, end: end), state: state)
  }
}
