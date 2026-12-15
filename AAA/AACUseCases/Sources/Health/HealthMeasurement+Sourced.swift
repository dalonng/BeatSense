import AANModels
import Foundation

extension HealthMeasurement {
  func sourced<Sample: Sendable>(_ sample: Sample) -> SourcedHealthSample<Sample> {
    SourcedHealthSample(
      sample: sample,
      sourceIdentifier: sourceIdentifier,
      deviceIdentifier: deviceIdentifier,
      duration: endDate.timeIntervalSince(startDate)
    )
  }
}
