import AACUseCases
import AANModels
import AARFoundation
import Foundation
import Observation

@MainActor
@Observable
final class TodayViewModel {
  enum Phase: Equatable {
    case loading
    case needsConnection
    case unavailable
    case restricted
    case ready
    case failed
  }

  enum SleepState: Equatable {
    case loading
    case needsConnection
    case empty
    case summary(SleepSummary)
    case failed
  }

  enum MeasurementState: Equatable, Sendable {
    case loading
    case empty
    case sample(value: Double, date: Date)
    case baselineSample(value: Double?, date: Date?, referenceMedian: Double?, status: TodayBaselineAssessment.Status)
    case heartRate(HeartRateSummary)
    case failed

    var timestamp: Date? {
      switch self {
      case let .heartRate(summary): summary.latest.date
      case let .sample(_, date): date
      case let .baselineSample(_, date, _, _): date
      case .loading, .empty, .failed: nil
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
  private(set) var isLoading = true
  private(set) var loadID = UUID()
  private(set) var canObserveHealthChanges = false
  private(set) var healthChangeID: UUID?
  /// Each card tracks its own reading independently.
  private let measurements = Dictionary(uniqueKeysWithValues: TodayHealthMetric.allCases.map { ($0, Measurement()) })

  @ObservationIgnored private var activeLoadToken: UUID?
  @ObservationIgnored private var pendingRequest = RefreshTodayHealth.Request.automatic
  @ObservationIgnored private var pendingHealthRefresh = false

  private let refreshTodayHealth = RefreshTodayHealth()
  private let launchManager: LaunchManager

  init(launchManager: LaunchManager) {
    self.launchManager = launchManager
  }

  func measurement(for metric: TodayHealthMetric) -> MeasurementState {
    measurements[metric]?.state ?? .loading
  }

  func refreshID(for metric: TodayHealthMetric) -> UUID? {
    measurements[metric]?.refreshID
  }

  func readTimeline(
    for metric: TodayHealthMetric,
    in interval: DateInterval,
    refreshID: UUID
  ) async throws -> [IntradayHealthPoint] {
    let points = try await refreshTodayHealth.readTimeline(for: metric, in: interval)
    guard !Task.isCancelled, self.refreshID(for: metric) == refreshID else {
      throw CancellationError()
    }
    return points
  }

  func connect() {
    guard phase == .needsConnection else {
      return
    }
    reload(.connect(.all))
  }

  func connectSleep() {
    guard sleepState == .needsConnection, !isLoading else {
      return
    }
    reload(.connect(.sleep))
  }

  func reload() {
    reload(.refresh)
  }

  func discardPendingAuthorization() {
    if case .connect = pendingRequest {
      pendingRequest = .automatic
    }
  }

  func revalidateReadings() {
    clearReadings()
    beginLoading()
    loadID = UUID()
  }

  func hideReadings() {
    // Invalidate in-flight reads before SwiftUI cancels the scene's task.
    activeLoadToken = nil
    isLoading = false
    clearReadings()
  }

  func receiveHealthChange() {
    guard canObserveHealthChanges, !Task.isCancelled else {
      return
    }
    healthChangeID = UUID()
  }

  func refreshAfterHealthChange(id: UUID, debounce: Duration = .milliseconds(500)) async {
    do {
      try await Task.sleep(for: debounce)
    } catch {
      return
    }
    guard id == healthChangeID, canObserveHealthChanges, !Task.isCancelled else {
      return
    }
    healthChangeID = nil
    if activeLoadToken != nil {
      pendingHealthRefresh = true
    } else {
      reload(.automatic)
    }
  }

  func discardPendingHealthRefresh() {
    healthChangeID = nil
    pendingHealthRefresh = false
  }

  func load(id: UUID) async {
    guard id == loadID, !Task.isCancelled else {
      return
    }
    let token = UUID()
    activeLoadToken = token
    pendingHealthRefresh = false
    defer { finishLoad(id: id, token: token) }

    let request = pendingRequest
    // Activation after the permission sheet can supersede this read. Carry the user's
    // backfill request into that refresh without presenting the permission sheet again.
    if case .connect = pendingRequest {
      pendingRequest = .refresh
    }
    beginLoading()

    await refreshTodayHealth(
      request,
      isCurrent: { id == loadID && token == activeLoadToken },
      onUpdate: apply
    )
  }

  func apply(_ update: RefreshTodayHealth.Update) {
    switch update {
    case .needsAuthorization:
      showStatus(.needsConnection)
    case .unavailable:
      showStatus(.unavailable)
    case .restricted:
      showStatus(.restricted)
    case .failed:
      showStatus(.failed)
    case .readingMeasurements:
      canObserveHealthChanges = true
      phase = .ready
    case .sleepNeedsAuthorization:
      sleepState = .needsConnection
    case let .sleep(summary):
      let state = summary.map(SleepState.summary) ?? .empty
      if sleepState != state {
        sleepState = state
      }
      recheckSleepHistoryIfRequested()
    case .sleepFailed:
      sleepState = .failed
      recheckSleepHistoryIfRequested()
    case let .measurement(metric, reading):
      apply(reading, for: metric)
    }
  }
}

private extension TodayViewModel {
  func recheckSleepHistoryIfRequested() {
    guard pendingRequest == .refresh else {
      return
    }
    pendingRequest = .automatic
    launchManager.recheck(LoadSleepHistory.self)
  }

  func reload(_ request: RefreshTodayHealth.Request) {
    guard !isLoading else {
      return
    }
    pendingRequest = request
    beginLoading()
    loadID = UUID()
  }

  func beginLoading() {
    isLoading = true
    if phase != .ready {
      phase = .loading
    }
  }

  func finishLoad(id: UUID, token: UUID) {
    guard token == activeLoadToken else {
      return
    }
    activeLoadToken = nil
    guard id == loadID else {
      return
    }
    isLoading = false
    pendingRequest = .automatic
    guard pendingHealthRefresh else {
      return
    }
    pendingHealthRefresh = false
    if healthChangeID == nil, canObserveHealthChanges, !Task.isCancelled {
      reload(.automatic)
    }
  }
}

private extension TodayViewModel {
  func clearReadings() {
    discardPendingHealthRefresh()
    sleepState = .loading
    for measurement in measurements.values {
      measurement.refreshID = nil
      measurement.state = .loading
    }
  }

  func apply(_ reading: RefreshTodayHealth.Reading, for metric: TodayHealthMetric) {
    guard let measurement = measurements[metric] else {
      return
    }
    let state = measurementState(for: reading)
    if measurement.state != state {
      measurement.state = state
    }
    measurement.refreshID = state == .failed ? nil : loadID
  }

  func showStatus(_ phase: Phase) {
    self.phase = phase
    canObserveHealthChanges = false
    clearReadings()
  }

  func measurementState(for reading: RefreshTodayHealth.Reading) -> MeasurementState {
    switch reading {
    case .empty: .empty
    case .failed: .failed
    case let .heartRate(summary): .heartRate(summary)
    case let .bloodOxygen(sample): .sample(value: sample.saturation, date: sample.date)
    case let .respiratoryRate(sample): .sample(value: sample.breathsPerMinute, date: sample.date)
    case let .restingHeartRate(sample, assessment):
      .baselineSample(
        value: sample?.beatsPerMinute,
        date: sample?.date,
        referenceMedian: nil,
        status: assessment.status
      )
    case let .heartRateVariability(sample, assessment):
      .baselineSample(
        value: sample?.sdnnMilliseconds,
        date: sample?.date,
        referenceMedian: assessment.todayValue,
        status: assessment.status
      )
    }
  }
}
