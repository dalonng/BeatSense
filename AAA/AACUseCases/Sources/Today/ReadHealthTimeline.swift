import AAJServices
import AANModels
import Dependencies
import Foundation

public struct ReadHealthTimeline: Sendable {
  @Dependency(\.healthMeasurementRepository) private var repository

  public init() {}

  /// Use only the measurements saved by a successful foreground sync.
  @concurrent public func callAsFunction(
    for metric: TodayHealthMetric,
    in interval: DateInterval, asOf now: Date
  ) async throws -> IntradayHealthReadings {
    let end = min(interval.end, now)
    guard interval.start < end else {
      return IntradayHealthReadings(points: [], latest: nil, respiratoryRateAverage: nil)
    }
    let samples = try await repository.measurements(for: metric, in: DateInterval(start: interval.start, end: end))
    try Task.checkCancellation()
    var timeline = IntradayHealthTimeline(interval: interval)
    for sample in samples {
      timeline.add(sample)
    }
    return timeline.readings
  }
}
