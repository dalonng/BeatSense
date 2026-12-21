import AAJServices
import Dependencies

struct PrepareHealthRead: Sendable {
  enum Status: String {
    case ready
    case needsAuthorization
    case unavailable
    case restricted
    case failed
    case cancelled
  }

  @Dependency(\.healthAuthorizationRepository) private var authorization

  func callAsFunction(requesting scope: HealthReadScope?) async -> Status {
    let interval = TodayLoadTrace.current?.start(.refresh, .prepare)
    let status = await prepare(requesting: scope)
    interval?.finish(status: status.rawValue)
    return status
  }

  private func prepare(requesting scope: HealthReadScope?) async -> Status {
    guard !Task.isCancelled else {
      return .cancelled
    }
    do {
      if let scope {
        try await authorization.requestReadAuthorization(for: scope)
      } else if try await authorization.needsAuthorizationRequest(for: .measurements) {
        return Task.isCancelled ? .cancelled : .needsAuthorization
      }
      return Task.isCancelled ? .cancelled : .ready
    } catch {
      guard !Task.isCancelled else {
        return .cancelled
      }
      switch error {
      case is CancellationError where scope != nil: return .needsAuthorization
      case HealthAuthorizationRepository.Failure.unavailable: return .unavailable
      case HealthAuthorizationRepository.Failure.restricted: return .restricted
      default: return .failed
      }
    }
  }
}
