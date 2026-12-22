import Foundation

/// A discrete cardio fitness measurement and its HealthKit end time.
public struct VO2MaxSample: Equatable, Sendable {
  public let millilitersPerKilogramPerMinute: Double
  public let date: Date

  public init(millilitersPerKilogramPerMinute: Double, date: Date) {
    self.millilitersPerKilogramPerMinute = millilitersPerKilogramPerMinute
    self.date = date
  }
}
