import AAJServices
import AANModels
import Foundation

struct HealthRefreshState: Sendable {
  enum SleepHistory: Sendable {
    case needsAuthorization
    case failed
    case verified(SleepSummaryRepository.RecentSleep)

    var recent: SleepSummaryRepository.RecentSleep? {
      guard case let .verified(recent) = self else {
        return nil
      }
      return recent
    }
  }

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
  var sleepHistory = SleepHistory.failed
  var sleepHeartRate = SleepHeartRate.loading

  var synchronized: Set<TodayHealthMetric> {
    Set(measurements.compactMapValues(\.revision).keys)
  }

  var snapshot: TodayHealthSnapshot {
    let assessment: TodayBaselineAssessment? = switch sleepHeartRate {
    case let .ready(assessment, _, _): assessment
    case .loading, .failed, .needsAuthorization: nil
    }
    return TodayHealthSnapshot(readings: measurements.mapValues(\.reading), sleep: sleep, sleepHeartRate: assessment)
  }
}

struct HealthRefreshPlan: Sendable {
  let now: Date
  let calendar: Calendar
  let requestsSleepAuthorization: Bool
  private(set) var metrics: Set<TodayHealthMetric>
  private(set) var includesSleep: Bool
  private let previousWindow: HealthRefreshState?

  var includesSleepHeartRate: Bool {
    includesSleep || metrics.contains(.heartRate)
  }

  /// Derive retained cards from the final plan, including any cross-window invalidations.
  var retained: HealthRefreshState {
    guard var state = previousWindow else {
      return HealthRefreshState(day: calendar.startOfDay(for: now), timeZone: calendar.timeZone)
    }
    for metric in metrics {
      state.measurements[metric] = nil
    }
    if includesSleep {
      state.sleep = nil
      state.sleepHistory = .failed
    }
    if includesSleepHeartRate {
      state.sleepHeartRate = .loading
    }
    return state
  }

  /// A notification can reach one scene after a different scene advanced the other input.
  /// Refresh the corresponding cards together instead of combining two generations of data.
  mutating func reconcileRetainedHeartRate(with revision: UUID?) {
    guard includesSleep, let retainedRevision = previousWindow?.measurements[.heartRate]?.revision,
          retainedRevision != revision
    else {
      return
    }
    metrics.insert(.heartRate)
  }

  mutating func reconcileRetainedSleep(with revision: UUID) {
    guard metrics.contains(.heartRate), let retainedRevision = previousWindow?.sleepHistory.recent?.revision,
          retainedRevision != revision
    else {
      return
    }
    includesSleep = true
    metrics.insert(.heartRateVariability)
  }

  func reusableSleepHeartRate(heartRevision: UUID, sleepRevision: UUID) -> SleepHeartRate? {
    guard let previousWindow,
          previousWindow.measurements[.heartRate]?.revision == heartRevision,
          previousWindow.sleepHistory.recent?.revision == sleepRevision,
          case .ready = previousWindow.sleepHeartRate
    else {
      return nil
    }
    return previousWindow.sleepHeartRate
  }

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
  }
}
