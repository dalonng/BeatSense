import Foundation

/// Recorded intensity in metabolic equivalents over an observed interval.
public struct PhysicalEffortSample: Sendable, Equatable {
  public let interval: DateInterval
  public let mets: Double

  public init(interval: DateInterval, mets: Double) {
    self.interval = interval
    self.mets = mets
  }
}
