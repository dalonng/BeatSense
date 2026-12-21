import AANModels
import Foundation
import SwiftData

enum BaselinePersistence {
  private typealias Baseline = HealthDataSchemaV3.Baseline

  static func baseline(for metric: TodayHealthMetric, in context: ModelContext) throws -> PersonalHealthBaseline? {
    try Task.checkCancellation()
    guard let record = try row(for: metric, in: context) else {
      return nil
    }
    // The next verified HRV import replaces legacy clock-based ranges, even on an empty delta.
    if metric == .heartRateVariability, record.period != nil {
      return nil
    }
    guard let value = record.value else {
      throw HealthMeasurementStore.StoreError.invalidBaseline
    }
    return value
  }

  /// Runs inside the measurement transaction. A missing range invalidates the last saved one.
  static func replace(
    _ baseline: PersonalHealthBaseline?,
    for metric: TodayHealthMetric,
    in context: ModelContext
  ) throws {
    if let baseline {
      context.insert(Baseline(baseline, for: metric))
    } else if let previous = try row(for: metric, in: context) {
      context.delete(previous)
    }
  }

  private static func row(for metric: TodayHealthMetric, in context: ModelContext) throws -> Baseline? {
    let kind = metric.rawValue
    var descriptor = FetchDescriptor<Baseline>(predicate: #Predicate { $0.metricRawValue == kind })
    descriptor.fetchLimit = 1
    return try context.fetch(descriptor).first
  }
}
