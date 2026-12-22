import AAKHealthKit
import Dependencies

/// Keep the app's connection choices independent of the system sample types.
public enum HealthReadScope: Sendable {
  case heartRate
  case measurements
  case sleep
  case samples
  case dateOfBirth
  case longevityProfile
  case physicalEffort
  case all

  var appleHealthScope: AppleHealthReadScope {
    switch self {
    case .heartRate: .heartRate
    case .measurements: .measurements
    case .sleep: .sleep
    case .samples: .samples
    case .dateOfBirth: .dateOfBirth
    case .longevityProfile: .longevityProfile
    case .physicalEffort: .physicalEffort
    case .all: .all
    }
  }
}

public struct HealthAuthorizationRepository: Sendable {
  public enum Failure: Error {
    case unavailable
    case restricted
    case authorizationFailed

    init(_ error: AppleHealthError) {
      switch error {
      case .unavailable: self = .unavailable
      case .restricted: self = .restricted
      case .authorizationFailed, .queryFailed: self = .authorizationFailed
      }
    }
  }

  @Dependency(\.appleHealthClient) private var appleHealth

  public init() {}

  /// A completed request says nothing about which samples are visible.
  public func needsAuthorizationRequest(for scope: HealthReadScope) async throws -> Bool {
    try Task.checkCancellation()
    do {
      return try await appleHealth.needsAuthorizationRequest(for: scope.appleHealthScope)
    } catch let error as AppleHealthError {
      throw Failure(error)
    }
  }

  /// Checks for a limited grant or a visible sample. An empty result cannot establish denial.
  public func hasReadAccess() async throws -> Bool {
    try Task.checkCancellation()
    do {
      return try await appleHealth.hasReadAccess()
    } catch let error as AppleHealthError {
      throw Failure(error)
    }
  }

  public func requestReadAuthorization(for scope: HealthReadScope) async throws {
    try Task.checkCancellation()
    do {
      try await appleHealth.requestReadAuthorization(for: scope.appleHealthScope)
    } catch let error as AppleHealthError {
      throw Failure(error)
    }
  }
}

private enum HealthAuthorizationRepositoryKey: DependencyKey {
  static let liveValue = HealthAuthorizationRepository()
}

public extension DependencyValues {
  var healthAuthorizationRepository: HealthAuthorizationRepository {
    get { self[HealthAuthorizationRepositoryKey.self] }
    set { self[HealthAuthorizationRepositoryKey.self] = newValue }
  }
}
