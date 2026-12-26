import AANModels
import Foundation
import HealthKit
import OSLog
import Synchronization

actor HealthKitDataSource {
  private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "BeatSense", category: "AppleHealth")

  struct Session {
    let store: HKHealthStore
    let authorization: HealthKitAuthorization

    init() {
      let store = HKHealthStore()
      self.store = store
      authorization = HealthKitAuthorization(store: store)
    }
  }

  private lazy var session = Session()

  /// Returns the latest visible heart rate, or nil when no measurement is visible.
  func latestHeartRate() async throws -> HeartRateSample? {
    let store = try availableSession().store
    do {
      return try await LatestHeartRateQuery().result(for: store)
    } catch HeartRateReadError.healthDataUnavailable {
      throw AppleHealthError.unavailable
    } catch {
      throw Self.serviceError(for: error, fallback: .queryFailed)
    }
  }

  func needsAuthorizationRequest(for scope: AppleHealthReadScope) async throws -> Bool {
    let authorization = try availableSession().authorization
    do {
      return try await authorization.needsAuthorizationRequest(for: scope)
    } catch {
      throw Self.serviceError(for: error, fallback: .authorizationFailed)
    }
  }

  func requestReadAuthorization(for scope: AppleHealthReadScope) async throws {
    let authorization = try availableSession().authorization
    do {
      try await authorization.requestReadAuthorization(for: scope)
    } catch {
      throw Self.serviceError(for: error, fallback: .authorizationFailed)
    }
  }

  func observeSampleChanges(_ consume: @Sendable (Set<HealthChange>) async -> Void) async throws {
    let metrics = Dictionary(uniqueKeysWithValues: TodayHealthMetric.allCases.map {
      (HealthKitTypes.quantityType(for: $0) as HKSampleType, $0)
    })
    try await observeChanges(for: HealthKitTypes.historySamples) { types in
      await consume(Set(types.compactMap { type in
        if type == HealthKitTypes.sleepAnalysis {
          return .sleep
        }
        return metrics[type].map(HealthChange.measurement)
      }))
    }
  }

  func observePhysicalEffort(_ consume: @Sendable () async -> Void) async throws {
    try await observeChanges(for: [HealthKitTypes.physicalEffort]) { _ in await consume() }
  }

  private func observeChanges(
    for types: Set<HKSampleType>, _ consume: @Sendable (Set<HKSampleType>) async -> Void
  ) async throws {
    let store = try availableSession().store
    let (changes, continuation) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
    // Coalesce bursts before waking the consumer. A single buffered event must not evict another type.
    let pending = Mutex<Set<HKSampleType>>([])
    var queries: [HKObserverQuery] = []
    for type in types {
      let query = HKObserverQuery(sampleType: type, predicate: nil) { _, completion, error in
        defer { completion() }
        if let error {
          let code = (error as NSError).code
          Self.logger.error("Apple Health observer failed, code \(code, privacy: .public).")
          return
        }
        pending.withLock { _ = $0.insert(type) }
        continuation.yield()
      }
      queries.append(query)
      HealthKitRequest.record(.observer, target: .init(type))
      store.execute(query)
    }

    defer {
      continuation.finish()
      queries.forEach(store.stop)
    }
    for await _ in changes {
      guard !Task.isCancelled else {
        return
      }
      let batch = pending.withLock { values in
        defer { values.removeAll() }
        return values
      }
      if !batch.isEmpty {
        await consume(batch)
      }
    }
  }

  func availableSession() throws -> Session {
    guard !Task.isCancelled else {
      throw CancellationError()
    }
    guard HKHealthStore.isHealthDataAvailable() else {
      throw AppleHealthError.unavailable
    }
    return session
  }

  static func serviceError(for error: any Error, fallback: AppleHealthError) -> any Error {
    if Task.isCancelled || error is CancellationError {
      return CancellationError()
    }

    switch (error as? HKError)?.code {
    case .errorHealthDataUnavailable:
      return AppleHealthError.unavailable
    case .errorHealthDataRestricted:
      return AppleHealthError.restricted
    case .errorUserCanceled:
      return CancellationError()
    default:
      let code = (error as NSError).code
      logger.error("Apple Health \(String(describing: fallback), privacy: .public), code \(code, privacy: .public).")
      return fallback
    }
  }
}
