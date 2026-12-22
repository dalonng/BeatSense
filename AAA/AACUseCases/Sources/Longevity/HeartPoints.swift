import AANModels
import Foundation

enum HeartPoints {
  /// The MET rule follows https://support.google.com/fit/answer/7619539.
  /// BeatSense prorates observed seconds. Missing days remain absent, while light activity can yield zero.
  static func daily(
    from samples: [PhysicalEffortSample], in interval: DateInterval, calendar: Calendar
  ) throws -> [Date: Double] {
    try Task.checkCancellation()
    guard interval.duration > 0, interval.duration.isFinite else {
      return [:]
    }
    var ordered = samples.filter {
      $0.mets.isFinite && $0.mets > 0 && $0.interval.duration.isFinite && $0.interval.duration > 0
        && $0.interval.start < interval.end && $0.interval.end > interval.start
    }
    try Task.checkCancellation()
    ordered.sort { $0.interval.start < $1.interval.start }

    // The union at ≥3 METs earns one point per minute. The union at ≥6 earns one additional point.
    // With starts in order, each union needs only its rightmost endpoint, even for nested samples.
    var activeEnd = interval.start
    var vigorousEnd = interval.start
    var seconds: [Date: TimeInterval] = [:]
    var day = DateInterval(start: interval.start, duration: 0)
    for sample in ordered {
      try Task.checkCancellation()
      var start = max(sample.interval.start, interval.start)
      let end = min(sample.interval.end, interval.end)
      while start < end {
        if start < day.start || start >= day.end {
          guard let localDay = calendar.dateInterval(of: .day, for: start), localDay.end > start else {
            throw ReadLongevity.LoadError.invalidCalendar
          }
          day = localDay
        }
        let stop = min(end, day.end)
        var earned: TimeInterval = 0
        if sample.mets >= 3 {
          earned += max(0, stop.timeIntervalSince(max(start, activeEnd)))
          activeEnd = max(activeEnd, stop)
        }
        if sample.mets >= 6 {
          earned += max(0, stop.timeIntervalSince(max(start, vigorousEnd)))
          vigorousEnd = max(vigorousEnd, stop)
        }
        seconds[day.start, default: 0] += earned
        start = stop
      }
    }
    try Task.checkCancellation()
    return seconds.mapValues { $0 / 60 }
  }
}
