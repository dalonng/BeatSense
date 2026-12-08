@testable import AAAFeatures
import AACUseCases
import AAJServices
@testable import AAKHealthKit
import AANModels
import Dependencies
import Foundation
import Testing

actor MockAppleHealthReader {
  private let sleepDirectory = TemporaryHealthHistoryDirectory()

  @MainActor func makeAppServices(synchronizeHealthHistory: SynchronizeHealthHistory) -> AppScreen.Services {
    withDependencies {
      $0.sleepSummaryRepository = SleepSummaryRepository(
        appleHealth: client,
        sleepStore: sleepDirectory.makeSleepStore()
      )
    } operation: {
      AppScreen.Services(appleHealth: client, synchronizeHealthHistory: synchronizeHealthHistory)
    }
  }

  nonisolated var client: AppleHealthClient {
    AppleHealthClient(
      readHeartRate: {
        Issue.record("Unexpected latest heart rate query")
        return nil
      },
      checkAuthorization: needsAuthorizationRequest(for:),
      requestAuthorization: requestReadAuthorization(for:),
      observeChanges: observeSampleChanges,
      readSleep: sleepSamples(in:),
      readChanges: sampleChanges(for:since:anchor:reusing:),
      readAuthorizationDates: earliestAuthorizedSampleDates
    )
  }

  private var metricsNeedingAuthorization: Set<TodayHealthMetric>
  private var requiresSleepAuthorization: Bool
  private let failedMetric: TodayHealthMetric?
  private var snapshots: [[HealthMeasurement]]
  private var earliestAuthorizedDates: [TodayHealthMetric: Date] = [:]
  private var suspendHeartRate = false
  private var suspendSleep = false
  private var suspendedQuery: CheckedContinuation<Void, Never>?
  private var queryStarted: CheckedContinuation<Void, Never>?

  private(set) var requestedScopes: [AppleHealthReadScope] = []
  var authorizationRequests: Int {
    requestedScopes.count
  }

  private(set) var queryStarts: [Date] = []
  private(set) var sleepQueries: [DateInterval] = []
  private var sleepSamples: [SleepSample] = []
  private var sleepError: AppleHealthError?

  init(
    samples: [HealthMeasurement] = [],
    needsAuthorizationRequest: Bool = false,
    needsSleepAuthorization: Bool = false,
    failedMetric: TodayHealthMetric? = nil
  ) {
    metricsNeedingAuthorization = needsAuthorizationRequest ? Set(TodayHealthMetric.allCases) : []
    requiresSleepAuthorization = needsAuthorizationRequest || needsSleepAuthorization
    self.failedMetric = failedMetric
    snapshots = [samples]
  }

  func needsAuthorizationRequest(for scope: AppleHealthReadScope) async throws -> Bool {
    switch scope {
    case .heartRate: metricsNeedingAuthorization.contains(.heartRate)
    case .measurements: !metricsNeedingAuthorization.isEmpty
    case .sleep: requiresSleepAuthorization
    case .all: !metricsNeedingAuthorization.isEmpty || requiresSleepAuthorization
    }
  }

  func requestReadAuthorization(for scope: AppleHealthReadScope) async throws {
    requestedScopes.append(scope)
    switch scope {
    case .heartRate:
      metricsNeedingAuthorization.remove(.heartRate)
    case .measurements:
      metricsNeedingAuthorization.removeAll()
    case .sleep:
      requiresSleepAuthorization = false
    case .all:
      metricsNeedingAuthorization.removeAll()
      requiresSleepAuthorization = false
    }
  }

  func observeSampleChanges(_ consume: @Sendable (AsyncStream<Void>) async -> Void) async throws {
    let (stream, continuation) = AsyncStream<Void>.makeStream()
    continuation.finish()
    await consume(stream)
  }

  func earliestAuthorizedSampleDates() async throws -> [TodayHealthMetric: Date] {
    earliestAuthorizedDates
  }

  func sleepSamples(in interval: DateInterval) async throws -> [SleepSample] {
    sleepQueries.append(interval)
    if suspendSleep {
      suspendSleep = false
      await suspendQuery()
    }
    if let sleepError {
      throw sleepError
    }
    return sleepSamples
  }

  func setSleepSamples(_ samples: [SleepSample]) {
    sleepSamples = samples
    sleepError = nil
  }

  func failSleepQuery() {
    sleepError = .queryFailed
  }

  func sampleChanges(
    for metric: TodayHealthMetric,
    since start: Date,
    anchor: Data?,
    reusing sampleIDs: Set<UUID>
  ) async throws -> HealthSampleBatch {
    queryStarts.append(start)
    if failedMetric == metric {
      throw AppleHealthError.queryFailed
    }
    let index = snapshots.count - 1
    let current = snapshots[index].filter { $0.metric == metric && $0.endDate >= start }
    let old = anchor?.first.map { snapshots[Int($0)] } ?? []
    let oldIDs = Set(old.lazy.filter { $0.metric == metric && $0.endDate >= start }.map(\.healthKitUUID))
    let currentIDs = Set(current.map(\.healthKitUUID))
    let added = current.filter { !oldIDs.contains($0.healthKitUUID) }
    if metric == .heartRate, suspendHeartRate {
      suspendHeartRate = false
      await suspendQuery()
    }
    return HealthSampleBatch(
      measurements: added.filter { !sampleIDs.contains($0.healthKitUUID) },
      seenSampleIDs: added.map(\.healthKitUUID),
      deletedSampleIDs: Array(oldIDs.subtracting(currentIDs)),
      anchor: Data([UInt8(index)])
    )
  }

  func replaceSamples(for metric: TodayHealthMetric, with samples: [HealthMeasurement]) {
    var current = snapshots[snapshots.count - 1]
    current.removeAll { $0.metric == metric }
    current += samples
    snapshots.append(current)
  }

  func requireAuthorization() {
    metricsNeedingAuthorization = Set(TodayHealthMetric.allCases)
  }

  func limitHistory(for metric: TodayHealthMetric, since date: Date) {
    earliestAuthorizedDates[metric] = date
  }

  func suspendNextHeartRateQuery() {
    suspendHeartRate = true
  }

  func suspendNextSleepQuery() {
    suspendSleep = true
  }

  private func suspendQuery() async {
    await withCheckedContinuation { continuation in
      suspendedQuery = continuation
      queryStarted?.resume()
      queryStarted = nil
    }
  }

  func waitForSuspendedQuery() async {
    if suspendedQuery != nil {
      return
    }
    await withCheckedContinuation { continuation in
      queryStarted = continuation
    }
  }

  func resumeSuspendedQuery() {
    suspendedQuery?.resume()
    suspendedQuery = nil
  }
}
