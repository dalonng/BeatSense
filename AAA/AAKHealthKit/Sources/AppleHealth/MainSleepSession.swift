import AANModels
import Foundation

enum MainSleepSession {
  static func summaries(
    from samples: [SleepSample],
    in interval: DateInterval,
    wakingSince firstDayStart: Date,
    calendar: Calendar
  ) -> [SleepSummary] {
    var sessions: [Session] = []
    var active: [SleepSample.State: Int] = [:]
    var previous = interval.start

    for boundary in boundaries(for: samples, in: interval) {
      if boundary.date > previous, let state = resolvedState(active) {
        record(state, from: previous, to: boundary.date, in: &sessions)
      }
      active[boundary.state, default: 0] += boundary.change
      previous = boundary.date
    }

    var results: [SleepSummary] = []
    for session in sessions where session.startDate >= interval.start && session.endDate >= firstDayStart {
      let summary = session.summary
      if let last = results.indices.last, calendar.isDate(results[last].endDate, inSameDayAs: summary.endDate) {
        // Sessions are chronological, so replacing on a tie selects the later wake time.
        if summary.asleepDuration >= results[last].asleepDuration {
          results[last] = summary
        }
      } else {
        results.append(summary)
      }
    }
    return results
  }
}

private extension MainSleepSession {
  struct Boundary {
    let date: Date
    let state: SleepSample.State
    let change: Int
  }

  struct Session {
    let startDate: Date
    var endDate: Date
    var durations: [SleepSample.State: TimeInterval] = [:]
    var pendingAwake: TimeInterval = 0

    var summary: SleepSummary {
      SleepSummary(startDate: startDate, endDate: endDate, stageDurations: durations)
    }
  }

  /// HealthKit supplies stages without a session ID. Keep short awakenings in the same session.
  static let maximumGap: TimeInterval = 90 * 60

  static func record(_ state: SleepSample.State, from start: Date, to end: Date, in sessions: inout [Session]) {
    let duration = end.timeIntervalSince(start)
    let last = sessions.indices.last
    if state == .awake {
      // Count this only if another sleep span later places it inside the same session.
      if let last {
        sessions[last].pendingAwake += duration
      }
      return
    }
    guard let last, start.timeIntervalSince(sessions[last].endDate) <= maximumGap else {
      sessions.append(Session(startDate: start, endDate: end, durations: [state: duration]))
      return
    }
    let awake = sessions[last].pendingAwake
    if awake > 0 {
      sessions[last].durations[.awake, default: 0] += awake
      sessions[last].pendingAwake = 0
    }
    sessions[last].durations[state, default: 0] += duration
    sessions[last].endDate = end
  }

  static func boundaries(for samples: [SleepSample], in interval: DateInterval) -> [Boundary] {
    var boundaries: [Boundary] = []
    boundaries.reserveCapacity(2 * samples.count)
    for sample in samples {
      let start = sample.interval.start
      let end = sample.interval.end
      guard start < end, end > interval.start, end <= interval.end else {
        continue
      }
      boundaries.append(Boundary(date: start, state: sample.state, change: 1))
      boundaries.append(Boundary(date: end, state: sample.state, change: -1))
    }
    boundaries.sort { $0.date < $1.date }
    return boundaries
  }

  static func resolvedState(_ active: [SleepSample.State: Int]) -> SleepSample.State? {
    if active[.awake, default: 0] > 0 {
      return .awake
    }
    let core = active[.core, default: 0] > 0
    let deep = active[.deep, default: 0] > 0
    let rem = active[.rem, default: 0] > 0
    switch (core, deep, rem) {
    case (true, false, false): return .core
    case (false, true, false): return .deep
    case (false, false, true): return .rem
    case (false, false, false): return active[.asleep, default: 0] > 0 ? .asleep : nil
    // Conflicting sources confirm sleep but do not establish a unique stage.
    default: return .asleep
    }
  }
}
