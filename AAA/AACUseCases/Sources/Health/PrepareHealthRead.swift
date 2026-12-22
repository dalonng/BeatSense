import AAJServices
import AARFoundation
import Dependencies
import Foundation

/// The window must establish read access before restoring a preview or starting a sync.
public struct PrepareHealthRead: Sendable {
  public enum Status: Equatable, Sendable {
    case ready
    case blocked(Reason)
    case cancelled
  }

  public enum Reason: Equatable, Sendable {
    case needsAuthorization
    case noVisibleData
    case unavailable
    case restricted
    case failed
  }

  @Dependency(\.healthAuthorizationRepository) private var authorization
  @Dependency(\.todaySnapshotRepository) private var snapshots

  public init() {}

  public func callAsFunction(requestAccess: Bool = false) async -> Status {
    guard !Task.isCancelled else {
      return .cancelled
    }
    let started = ContinuousClock.now
    let status = await evaluate(requestAccess: requestAccess)
    guard !Task.isCancelled else {
      return .cancelled
    }
    if case .blocked = status {
      // Clear just the disposable preview. A later check in another window supersedes this write.
      do {
        try await snapshots.replace(.init(readings: [:], sleep: nil), asOf: .now, timeZone: .current, started: started)
      } catch {
        if !Task.isCancelled {
          AppLogging.logger(category: "HealthHistory")
            .error("Could not clear the Today preview, code \((error as NSError).code).")
        }
      }
    }
    return Task.isCancelled ? .cancelled : status
  }

  private func evaluate(requestAccess: Bool) async -> Status {
    do {
      if requestAccess {
        try await authorization.requestReadAuthorization(for: .all)
      }
      // Existing connections stay usable when only the profile or Physical Effort request is outstanding.
      if try await authorization.needsAuthorizationRequest(for: .samples) {
        return .blocked(.needsAuthorization)
      }
      // A completed sheet also covers a user who turned every switch off.
      return try await authorization.hasReadAccess() ? .ready : .blocked(.noVisibleData)
    } catch {
      switch error {
      case is CancellationError where requestAccess: return .blocked(.needsAuthorization)
      case HealthAuthorizationRepository.Failure.unavailable: return .blocked(.unavailable)
      case HealthAuthorizationRepository.Failure.restricted: return .blocked(.restricted)
      default: return .blocked(.failed)
      }
    }
  }
}
