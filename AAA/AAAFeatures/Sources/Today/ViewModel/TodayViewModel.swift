import AACUseCases
import AANModels
import Foundation
import Observation

@MainActor
@Observable
final class TodayViewModel {
  enum Phase: Equatable {
    case loading
    case ready
    case failed
  }

  enum SleepState: Equatable {
    case loading
    case empty
    case session(SleepSession)
    case failed
  }

  enum MeasurementState: Equatable, Sendable {
    case loading
    case empty
    case sample(value: Double, date: Date)
    case respiratoryRateAverage(DailyHealthValue)
    case baselineSample(value: Double?, date: Date?, assessment: TodayBaselineAssessment)
    case heartRate(HeartRateSummary)
    case failed

    var timestamp: Date? {
      switch self {
      case let .heartRate(summary): summary.latest.date
      case let .sample(_, date): date
      case let .baselineSample(_, date, _): date
      case .loading, .empty, .failed, .respiratoryRateAverage: nil
      }
    }
  }

  @MainActor
  @Observable
  fileprivate final class Measurement {
    var state = MeasurementState.loading
    /// A fresh query can change earlier chart points even if the latest card value is unchanged.
    var refreshID: UUID?
  }

  private(set) var phase = Phase.loading
  private(set) var sleepState = SleepState.loading
  private(set) var sleepHeartRate = SleepHeartRate.loading
  /// The detail chart only observes the verified series in sleepHeartRate.
  private var sleepHeartRatePreview: TodayBaselineAssessment?
  /// The card can show a summary while the detail still waits for verified session intervals.
  private(set) var sleepSummary: SleepSummary?
  let refresh: HealthRefreshCoordinator

  /// Each card tracks its own reading independently.
  private let measurements = Dictionary(uniqueKeysWithValues: TodayHealthMetric.allCases.map { ($0, Measurement()) })

  private let readHealthTimeline = ReadHealthTimeline()

  init(refresh: HealthRefreshCoordinator) {
    self.refresh = refresh
  }

  func measurement(for metric: TodayHealthMetric) -> MeasurementState {
    measurements[metric]?.state ?? .loading
  }

  var sleepHeartRateMeasurement: MeasurementState {
    let assessment: TodayBaselineAssessment
    switch sleepHeartRate {
    case .loading:
      guard let sleepHeartRatePreview else {
        return .loading
      }
      assessment = sleepHeartRatePreview
    case .failed: return .failed
    case let .ready(verified, _, _): assessment = verified
    }
    // This row represents one main sleep. It has no fallback to a previous night or a daytime pulse.
    return .baselineSample(value: nil, date: nil, assessment: assessment)
  }

  func refreshID(for metric: TodayHealthMetric) -> UUID? {
    measurements[metric]?.refreshID
  }

  func readTimeline(
    for metric: TodayHealthMetric,
    in interval: DateInterval,
    refreshID: UUID
  ) async throws -> IntradayHealthReadings {
    let readings = try await readHealthTimeline(for: metric, in: interval)
    guard !Task.isCancelled, self.refreshID(for: metric) == refreshID else {
      throw CancellationError()
    }
    return readings
  }

  func apply(_ update: RefreshHealthHistory.Update) {
    switch update {
    case .failed:
      phase = .failed
      clearReadings()
    case .synchronized:
      break
    case .snapshot, .readingMeasurements:
      showCards(for: update)
    case let .sleep(session):
      applySleep(session.map(SleepState.session) ?? .empty)
    case .sleepFailed:
      applySleep(.failed)
    case let .sleepHeartRate(result):
      sleepHeartRatePreview = nil
      if sleepHeartRate != result {
        sleepHeartRate = result
      }
    case let .measurement(metric, reading):
      apply(reading, for: metric)
    }
  }
}

private extension TodayViewModel {
  func showCards(for update: RefreshHealthHistory.Update) {
    if case let .snapshot(snapshot) = update {
      guard phase == .loading else {
        return
      }
      sleepSummary = snapshot.sleep
      sleepHeartRatePreview = snapshot.sleepHeartRate
      for (metric, reading) in snapshot.readings {
        // A preview never unlocks detail queries or supplies a refresh identity.
        measurements[metric]?.state = measurementState(for: reading)
      }
    }
    if phase != .ready {
      phase = .ready
    }
  }

  func applySleep(_ nextState: SleepState) {
    let summary: SleepSummary? = if case let .session(session) = nextState {
      session.summary
    } else {
      nil
    }
    if sleepSummary != summary {
      sleepSummary = summary
    }
    if sleepState != nextState {
      sleepState = nextState
    }
  }

  func clearReadings() {
    applySleep(.loading)
    sleepHeartRatePreview = nil
    sleepHeartRate = .loading
    for measurement in measurements.values {
      measurement.refreshID = nil
      measurement.state = .loading
    }
  }

  func apply(_ reading: TodayHealthReading, for metric: TodayHealthMetric) {
    guard let measurement = measurements[metric] else {
      return
    }
    let state = measurementState(for: reading)
    if measurement.state != state {
      measurement.state = state
    }
    measurement.refreshID = state == .failed ? nil : refresh.loadID
  }

  func measurementState(for reading: TodayHealthReading) -> MeasurementState {
    switch reading {
    case .empty: .empty
    case .failed: .failed
    case let .heartRate(summary): .heartRate(summary)
    case let .bloodOxygen(sample): .sample(value: sample.saturation, date: sample.date)
    case let .respiratoryRateAverage(average): .respiratoryRateAverage(average)
    case let .restingHeartRate(sample, assessment):
      .baselineSample(value: sample?.beatsPerMinute, date: sample?.date, assessment: assessment)
    case let .heartRateVariability(sample, assessment):
      .baselineSample(value: sample?.sdnnMilliseconds, date: sample?.date, assessment: assessment)
    }
  }
}
