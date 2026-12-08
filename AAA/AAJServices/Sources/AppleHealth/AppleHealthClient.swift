import AAKHealthKit
import AANModels
import Foundation

public struct AppleHealthClient: Sendable {
  public static let shared = AppleHealthClient()

  let readHeartRate: @Sendable () async throws -> HeartRateSample?
  let checkAuthorization: @Sendable (AppleHealthReadScope) async throws -> Bool
  let requestAuthorization: @Sendable (AppleHealthReadScope) async throws -> Void
  let observeChanges: @Sendable (@Sendable (AsyncStream<Void>) async -> Void) async throws -> Void
  let readSleep: @Sendable (DateInterval) async throws -> [SleepSample]
  let readChanges: @Sendable (TodayHealthMetric, Date, Data?, Set<UUID>) async throws -> HealthSampleBatch
  let readAuthorizationDates: @Sendable () async throws -> [TodayHealthMetric: Date]
}

public extension AppleHealthClient {
  /// Copies of the client share the same HealthKit store and authorization requests.
  init() {
    let source = HealthKitDataSource()
    self.init(
      readHeartRate: source.latestHeartRate,
      checkAuthorization: source.needsAuthorizationRequest,
      requestAuthorization: source.requestReadAuthorization,
      observeChanges: source.observeSampleChanges,
      readSleep: source.sleepSamples,
      readChanges: source.sampleChanges,
      readAuthorizationDates: source.earliestAuthorizedSampleDates
    )
  }

  /// Returns the latest visible heart rate, or nil when no measurement is visible.
  func latestHeartRate() async throws -> HeartRateSample? {
    try await readHeartRate()
  }

  /// Whether the system would show the read authorization sheet for these types.
  func needsAuthorizationRequest(for scope: AppleHealthReadScope) async throws -> Bool {
    try await checkAuthorization(scope)
  }

  /// Completion signals that the system finished the request. Read access remains private.
  func requestReadAuthorization(for scope: AppleHealthReadScope) async throws {
    try await requestAuthorization(scope)
  }

  /// Observes sample changes for the lifetime of `consume`. Cancellation stops observation.
  func observeSampleChanges(_ consume: @Sendable (AsyncStream<Void>) async -> Void) async throws {
    try await observeChanges(consume)
  }

  /// Returns visible sleep and wake intervals with their original endpoints.
  func sleepSamples(in interval: DateInterval) async throws -> [SleepSample] {
    try await readSleep(interval)
  }

  /// Returns a page for a stable lower bound. Both ID lists are empty when caught up.
  /// Pass reusable IDs only for immutable parents fully imported for this lower bound.
  func sampleChanges(
    for metric: TodayHealthMetric,
    since start: Date,
    anchor: Data?,
    reusing sampleIDs: Set<UUID>
  ) async throws -> HealthSampleBatch {
    try await readChanges(metric, start, anchor, sampleIDs)
  }

  /// Only types with limited read access report an earliest date.
  func earliestAuthorizedSampleDates() async throws -> [TodayHealthMetric: Date] {
    try await readAuthorizationDates()
  }
}
