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
    #if AABDEVELOP
      let start = ContinuousClock.now
    #endif
    let status = await prepare(requesting: scope)
    #if AABDEVELOP
      TodayLoadTrace.current?.record(.refresh, .prepare, start.duration(to: .now), status: status.rawValue)
    #endif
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
