import AANModels
import Foundation

enum MainSleepSession {
  /// A correction reads neighboring nights for context. Replace only its wake days, keeping
  /// the chart for the current local day from the same resolved intervals as its summary.
  static func batch(
    from samples: [SleepSample], in interval: DateInterval, wakeDays: ClosedRange<Date>,
    calendar: Calendar, retainingStagesFor currentDay: Date?
  ) -> SleepHistoryChanges.Batch {
    let resolved = sessions(from: samples, in: interval, wakingSince: wakeDays.lowerBound, calendar: calendar)
      .filter { wakeDays.contains(calendar.startOfDay(for: $0.summary.endDate)) }
    let todaySession = currentDay.flatMap { day in
      resolved.last { calendar.isDate($0.summary.endDate, inSameDayAs: day) }
    }
    var asleepByWakeDay: [Date: [DateInterval]] = [:]
    if let currentDay, let first = HealthHistory.trendStart(at: currentDay, calendar: calendar) {
      for session in resolved where session.summary.endDate >= first {
        asleepByWakeDay[calendar.startOfDay(for: session.summary.endDate)] = session.asleepIntervals
      }
    }
    return SleepHistoryChanges.Batch(
      wakeDays: wakeDays, summaries: resolved.map(\.summary), todaySession: todaySession,
      asleepByWakeDay: asleepByWakeDay
    )
  }

  static func sessions(
    from samples: [SleepSample],
    in interval: DateInterval,
    wakingSince firstDayStart: Date,
    calendar: Calendar
  ) -> [SleepSession] {
    var results: [SleepSession] = []
    let stages = resolvedStages(from: samples, in: interval)
    var sessionStart: Int?
    var lastSleep: Int?

    func finishSession() {
      // Only explicit awakenings between the first and last sleep intervals belong to the session.
      guard let sessionStart, let lastSleep,
            stages[sessionStart].interval.start >= interval.start, stages[lastSleep].interval.end >= firstDayStart,
            let session = SleepSession(stages: Array(stages[sessionStart ... lastSleep]))
      else {
        return
      }
      if let last = results.indices.last,
         calendar.isDate(results[last].summary.endDate, inSameDayAs: session.summary.endDate)
      {
        // Sessions are chronological, so replacing on a tie selects the later wake time.
        if session.summary.asleepDuration >= results[last].summary.asleepDuration {
          results[last] = session
        }
      } else {
        results.append(session)
      }
    }

    for index in stages.indices where stages[index].state != .awake {
      if let lastSleep, stages[index].interval.start.timeIntervalSince(stages[lastSleep].interval.end) > maximumGap {
        finishSession()
        sessionStart = nil
      }
      if sessionStart == nil {
        sessionStart = index
      }
      lastSleep = index
    }
    finishSession()
    return results
  }
}

private extension MainSleepSession {
  struct Boundary {
    let date: Date
    let state: SleepSample.State
    let change: Int
  }

  /// HealthKit supplies stages without a session ID. Keep short awakenings in the same session.
  static let maximumGap: TimeInterval = 90 * 60

  static func resolvedStages(from samples: [SleepSample], in interval: DateInterval) -> [SleepSample] {
    var stages: [SleepSample] = []
    var active: [SleepSample.State: Int] = [:]
    var previous = interval.start
    for boundary in boundaries(for: samples, in: interval) {
      if boundary.date > previous, let state = resolvedState(active) {
        var start = previous
        // Duplicate sources can add boundaries without changing the stage. Preserve any real gaps.
        if let last = stages.last, last.state == state, last.interval.end == previous {
          start = last.interval.start
          stages.removeLast()
        }
        stages.append(SleepSample(interval: DateInterval(start: start, end: boundary.date), state: state))
      }
      active[boundary.state, default: 0] += boundary.change
      previous = boundary.date
    }
    return stages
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
