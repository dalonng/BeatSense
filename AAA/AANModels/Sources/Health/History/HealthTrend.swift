public struct HealthTrend: Equatable, Sendable {
  public let readings: [DailyHealthValue]
  public let baseline: PersonalHealthBaseline?

  public init(readings: [DailyHealthValue], baseline: PersonalHealthBaseline?) {
    self.readings = readings
    self.baseline = baseline
  }
}
