import AANModels
import Foundation

struct HealthRefreshState: Sendable {
  struct Measurement: Sendable, Equatable {
    let reading: TodayHealthReading
    // A local read can fail after the trend has already committed.
    let revision: UUID?
    var firstExpiringSample: Date?
  }

  var day: Date?
  var timeZone: TimeZone?
  var measurements: [TodayHealthMetric: Measurement] = [:]
  var sleep: SleepSummary?

  var synchronized: Set<TodayHealthMetric> {
    Set(measurements.compactMapValues(\.revision).keys)
  }

  var snapshot: TodayHealthSnapshot {
    TodayHealthSnapshot(readings: measurements.mapValues(\.reading), sleep: sleep)
  }
}

struct HealthRefreshPlan: Sendable {
  let now: Date
  let calendar: Calendar
  let requestsSleepAuthorization: Bool
  let metrics: Set<TodayHealthMetric>
  let includesSleep: Bool
  let retained: HealthRefreshState
  private let previousWindow: HealthRefreshState?

  func reusableReading(for metric: TodayHealthMetric, revision: UUID) -> HealthRefreshState.Measurement? {
    guard let previous = previousWindow?.measurements[metric], previous.revision == revision,
          previous.reading != .failed
    else {
      return nil
    }
    // An unchanged anchor says nothing about samples leaving the rolling seven-day window.
    if let date = previous.firstExpiringSample {
      guard let start = HealthHistory.recentReadingStart(at: now, calendar: calendar), date >= start else {
        return nil
      }
    }
    return previous
  }

  init(request: RefreshHealthHistory.Request, previous: HealthRefreshState, now: Date, calendar: Calendar) {
    self.now = now
    self.calendar = calendar
    requestsSleepAuthorization = request == .connect(.sleep)
    let day = calendar.startOfDay(for: now)
    let sameWindow = previous.day == day && previous.timeZone == calendar.timeZone
    previousWindow = sameWindow ? previous : nil
    let changes: Set<HealthChange>
    switch request {
    case let .changes(types) where sameWindow:
      changes = types
    case .connect(.sleep) where sameWindow:
      changes = [.sleep]
    default:
      metrics = Set(TodayHealthMetric.allCases)
      includesSleep = true
      retained = HealthRefreshState(day: day, timeZone: calendar.timeZone)
      return
    }
    var affected = Set(changes.compactMap { change -> TodayHealthMetric? in
      guard case let .measurement(metric) = change else {
        return nil
      }
      return metric
    })
    // Recheck both inputs even for a correction to just one of them.
    includesSleep = changes.contains(.sleep) || affected.contains(.heartRateVariability)
    if includesSleep {
      affected.insert(.heartRateVariability)
    }
    metrics = affected
    var state = previous
    // An interrupted or failed metric must not inherit an earlier successful verification.
    for metric in metrics {
      state.measurements[metric] = nil
    }
    if includesSleep {
      state.sleep = nil
    }
    retained = state
  }
}
