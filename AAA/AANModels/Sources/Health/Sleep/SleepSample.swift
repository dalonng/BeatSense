import Foundation

/// A transient interval of recorded sleep or wakefulness. Samples from different sources may overlap.
public struct SleepSample: Equatable, Sendable {
  public enum State: Hashable, Sendable {
    case awake
    case asleep
    case rem
    case core
    case deep
  }

  public let interval: DateInterval
  public let state: State

  public init(interval: DateInterval, state: State) {
    self.interval = interval
    self.state = state
  }
}
