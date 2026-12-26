import AACUseCases
import Foundation
import Observation

/// One per window. Only a verified window owns a set of tabs and their readings.
@MainActor
@Observable
final class HealthAccessViewModel {
  enum Phase {
    case checking
    case onboarding(PrepareHealthRead.Reason)
    case connected(AppViewModel)
  }

  struct Check: Equatable {
    let id = UUID()
    let requestAccess: Bool
  }

  private(set) var phase = Phase.checking
  private(set) var check: Check?
  private let prepare = PrepareHealthRead()

  func activate() {
    // The system sheet can make the scene inactive while its request is still in flight.
    if check == nil {
      check = Check(requestAccess: false)
    }
  }

  func suspend() {
    check = nil
    if case let .connected(app) = phase {
      app.suspend()
    }
  }

  func continueOnboarding() {
    guard case let .onboarding(reason) = phase, check == nil else {
      return
    }
    check = Check(requestAccess: reason == .needsAuthorization)
  }

  func run(_ check: Check) async {
    guard check == self.check else {
      return
    }
    let status = await prepare(requestAccess: check.requestAccess)
    finish(status, for: check)
  }

  func finish(_ status: PrepareHealthRead.Status, for check: Check) {
    guard check == self.check, !Task.isCancelled else {
      return
    }
    self.check = nil
    switch status {
    case .ready:
      if case let .connected(app) = phase {
        app.activate()
      } else {
        let app = AppViewModel()
        app.activate()
        phase = .connected(app)
      }
    case let .blocked(reason):
      close(reason)
    case .cancelled:
      break
    }
  }

  func refresh(id: UUID) async {
    guard case let .connected(app) = phase, id == app.history.loadID, !app.isSuspended else {
      return
    }
    // A change can arrive without a scene transition, for example with Health open alongside us.
    if case .changes = app.history.pendingRequest {
      let status = await prepare()
      guard !Task.isCancelled, !app.isSuspended, id == app.history.loadID else {
        return
      }
      if case let .blocked(reason) = status {
        close(reason)
        return
      }
      guard status == .ready else {
        return
      }
    }
    await app.refresh(id: id)
  }

  private func close(_ reason: PrepareHealthRead.Reason) {
    UserDefaults.standard.lastHealthSync = nil
    suspend()
    phase = .onboarding(reason)
  }
}
