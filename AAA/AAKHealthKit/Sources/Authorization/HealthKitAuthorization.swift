import HealthKit

/// Coordinates read authorization requests from windows sharing a HealthKit store.
public actor HealthKitAuthorization {
  public enum Error: Swift.Error {
    case unknownRequestStatus
  }

  private let store: HKHealthStore
  private var activeRequest: (types: Set<HKSampleType>, task: Task<Void, any Swift.Error>)?

  public init(store: HKHealthStore) {
    self.store = store
  }

  /// Whether HealthKit would present an authorization sheet for this scope.
  public func needsAuthorizationRequest(for scope: AppleHealthReadScope) async throws -> Bool {
    switch try await store.statusForAuthorizationRequest(toShare: [], read: scope.readTypes) {
    case .shouldRequest: true
    case .unnecessary: false
    default: throw Error.unknownRequestStatus
    }
  }

  /// Waits for the system request to finish. Read access is determined by sample visibility.
  public func requestReadAuthorization(for scope: AppleHealthReadScope) async throws {
    let types = scope.readTypes
    while let activeRequest {
      if activeRequest.types.isSuperset(of: types) {
        try await activeRequest.task.value
        return
      }
      // A sheet for a different scope may have resolved some of these types.
      _ = await activeRequest.task.result
      guard try await needsAuthorizationRequest(for: scope) else {
        return
      }
    }
    guard !Task.isCancelled else {
      throw CancellationError()
    }

    // The system sheet is shared and can outlive the window that initiated it.
    let task = Task {
      defer { activeRequest = nil }
      try await store.requestAuthorization(toShare: [], read: types)
    }
    activeRequest = (types, task)
    try await task.value
  }
}
