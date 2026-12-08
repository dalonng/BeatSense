import AAKHealthKit
import Dependencies

struct PrepareHealthRead: Sendable {
  enum Status {
    case ready
    case needsAuthorization
    case unavailable
    case restricted
    case failed
    case cancelled
  }

  @Dependency(\.appleHealthClient) private var appleHealth

  func callAsFunction(requesting scope: AppleHealthReadScope?) async -> Status {
    guard !Task.isCancelled else {
      return .cancelled
    }
    do {
      if let scope {
        try await appleHealth.requestReadAuthorization(for: scope)
      } else if try await appleHealth.needsAuthorizationRequest(for: .measurements) {
        return Task.isCancelled ? .cancelled : .needsAuthorization
      }
      return Task.isCancelled ? .cancelled : .ready
    } catch {
      guard !Task.isCancelled else {
        return .cancelled
      }
      switch error {
      case is CancellationError where scope != nil: return .needsAuthorization
      case AppleHealthError.unavailable: return .unavailable
      case AppleHealthError.restricted: return .restricted
      default: return .failed
      }
    }
  }
}
