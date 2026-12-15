import AANModels
import Foundation

struct HealthRefreshState: Sendable {
  var day: Date?
  var timeZone: TimeZone?
  var readings: [TodayHealthMetric: TodayHealthReading] = [:]
  var synchronized: Set<TodayHealthMetric> = []
  var sleep: SleepSummary?

  var snapshot: TodayHealthSnapshot {
    TodayHealthSnapshot(readings: readings, sleep: sleep)
  }
}

struct HealthRefreshPlan: Sendable {
  let metrics: Set<TodayHealthMetric>
  let includesSleep: Bool
  let retained: HealthRefreshState
  /// Verified readings from the same local day and time zone that can be reused when HealthKit reports an empty delta.
  let reusableReadings: [TodayHealthMetric: TodayHealthReading]

  init(request: RefreshHealthHistory.Request, previous: HealthRefreshState, now: Date, calendar: Calendar) {
    let day = calendar.startOfDay(for: now)
    let sameWindow = previous.day == day && previous.timeZone == calendar.timeZone
    reusableReadings = sameWindow ? previous.readings.filter { $0.value != .failed } : [:]
    guard case let .changes(changes) = request, sameWindow else {
      metrics = Set(TodayHealthMetric.allCases)
      includesSleep = true
      retained = HealthRefreshState(day: day, timeZone: calendar.timeZone)
      return
    }
    metrics = Set(changes.compactMap { change in
      guard case let .measurement(metric) = change else {
        return nil
      }
      return metric
    })
    includesSleep = changes.contains(.sleep)
    var state = previous
    // An interrupted or failed metric must not inherit an earlier successful verification.
    state.synchronized.subtract(metrics)
    for metric in metrics {
      state.readings[metric] = nil
    }
    if includesSleep {
      state.sleep = nil
    }
    retained = state
  }
}
