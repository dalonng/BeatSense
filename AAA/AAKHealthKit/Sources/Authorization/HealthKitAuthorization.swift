import HealthKit

/// Coordinates read authorization requests from windows sharing a HealthKit store.
public actor HealthKitAuthorization {
  public enum Error: Swift.Error {
    case unknownRequestStatus
  }

  private let store: HKHealthStore
  private var activeRequest: (types: Set<HKObjectType>, task: Task<Void, any Swift.Error>)?

  public init(store: HKHealthStore) {
    self.store = store
  }

  /// Whether HealthKit would present an authorization sheet for this scope.
  public func needsAuthorizationRequest(for scope: AppleHealthReadScope) async throws -> Bool {
    // An activation can race an optional request in another window. Onboarding checks stay independent.
    if scope == .dateOfBirth || scope == .longevityProfile || scope == .physicalEffort,
       let activeRequest, !activeRequest.types.isDisjoint(with: scope.readTypes)
    {
      _ = await activeRequest.task.result
      try Task.checkCancellation()
    }
    HealthKitRequest.record(.authorizationStatus, target: .init(scope))
    switch try await store.statusForAuthorizationRequest(toShare: [], read: scope.readTypes) {
    case .shouldRequest: return true
    case .unnecessary: return false
    default: throw Error.unknownRequestStatus
    }
  }

  /// Waits for the system request to finish. Read access remains private.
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
      HealthKitRequest.record(.authorizationRequest, target: .init(scope))
      try await store.requestAuthorization(toShare: [], read: types)
    }
    activeRequest = (types, task)
    try await task.value
  }
}
