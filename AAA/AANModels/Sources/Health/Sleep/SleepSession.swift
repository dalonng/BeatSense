import Foundation

/// A main sleep and its resolved, non-overlapping intervals.
public struct SleepSession: Equatable, Sendable {
  public let stages: [SleepSample]
  public let summary: SleepSummary

  /// A recording may span adjacent sleep stages, but never a gap or an awakening.
  public var asleepIntervals: [DateInterval] {
    var intervals: [DateInterval] = []
    for stage in stages where stage.state != .awake {
      if let previous = intervals.last, previous.end == stage.interval.start {
        intervals[intervals.count - 1] = DateInterval(start: previous.start, end: stage.interval.end)
      } else {
        intervals.append(stage.interval)
      }
    }
    return intervals
  }

  public init?(stages: [SleepSample]) {
    guard let first = stages.first, let last = stages.last,
          first.state != .awake, last.state != .awake,
          last.interval.end.timeIntervalSince(first.interval.start).isFinite
    else {
      return nil
    }
    var durations: [SleepSample.State: TimeInterval] = [:]
    var previousEnd = first.interval.start
    for stage in stages {
      let interval = stage.interval
      guard interval.start >= previousEnd, interval.duration.isFinite, interval.duration > 0 else {
        return nil
      }
      durations[stage.state, default: 0] += interval.duration
      previousEnd = interval.end
    }
    self.stages = stages
    summary = SleepSummary(startDate: first.interval.start, endDate: last.interval.end, stageDurations: durations)
  }
}
