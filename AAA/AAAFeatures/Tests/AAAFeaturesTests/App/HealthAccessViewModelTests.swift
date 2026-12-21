@testable import AAAFeatures
import AACUseCases
import Testing

@MainActor
struct HealthAccessViewModelTests {
  @Test func `only an explicit tap can request access and returning from the sheet keeps that request`() throws {
    let access = HealthAccessViewModel()
    access.continueOnboarding()
    #expect(access.check == nil)
    access.activate()
    let initial = try #require(access.check)
    #expect(!initial.requestAccess)
    access.finish(.blocked(.needsAuthorization), for: initial)
    #expect(access.check == nil)

    access.continueOnboarding()
    let request = try #require(access.check)
    #expect(request.requestAccess)
    access.continueOnboarding()
    access.activate()
    #expect(access.check == request)

    access.finish(.blocked(.noVisibleData), for: request)
    guard case .onboarding(.noVisibleData) = access.phase else {
      Issue.record("Finishing a sheet alone must not reveal the tabs.")
      return
    }
    #expect(access.check == nil)
  }

  @Test func `returning from Settings checks access without reopening the sheet`() throws {
    let access = HealthAccessViewModel()
    access.activate()
    try access.finish(.blocked(.noVisibleData), for: #require(access.check))

    access.suspend()
    access.activate()
    let unchanged = try #require(access.check)
    #expect(!unchanged.requestAccess)
    access.finish(.blocked(.noVisibleData), for: unchanged)
    guard case .onboarding(.noVisibleData) = access.phase else {
      Issue.record("Returning without readable data must keep the tabs closed.")
      return
    }

    access.suspend()
    access.activate()
    let restored = try #require(access.check)
    #expect(!restored.requestAccess)
    access.finish(.ready, for: restored)
    guard case let .connected(app) = access.phase else {
      Issue.record("A successful recheck should start the first load.")
      return
    }
    #expect(app.history.isInitialLoad)
    access.continueOnboarding()
    #expect(access.check == nil)
  }

  @Test func `a late access result cannot override a timeout or a newer retry`() throws {
    let access = HealthAccessViewModel()
    access.activate()
    let expired = try #require(access.check)
    access.finish(.blocked(.failed), for: expired)
    access.continueOnboarding()
    let retry = try #require(access.check)
    access.finish(.ready, for: expired)
    #expect(access.check == retry)
    guard case .onboarding(.failed) = access.phase else {
      Issue.record("The expired check must not expose any tabs.")
      return
    }
    access.finish(.ready, for: retry)
    access.finish(.blocked(.failed), for: retry)
    guard case .connected = access.phase else {
      Issue.record("A stale timeout must not close a verified session.")
      return
    }
  }

  @Test(arguments: [
    PrepareHealthRead.Reason.noVisibleData, .restricted, .unavailable, .failed,
  ]) func `loss of verified access closes both tabs and retries without presenting a sheet`(
    reason: PrepareHealthRead.Reason
  ) throws {
    let access = HealthAccessViewModel()
    access.activate()
    try access.finish(.ready, for: #require(access.check))
    guard case let .connected(app) = access.phase else {
      Issue.record("Expected a verified session.")
      return
    }
    app.today.apply(.readingMeasurements)
    access.suspend()
    access.activate()
    #expect(app.isSuspended)
    try access.finish(.blocked(reason), for: #require(access.check))
    guard case let .onboarding(actual) = access.phase else {
      Issue.record("The previous session must be closed.")
      return
    }
    #expect(actual == reason)
    #expect(!app.history.isLoading)
    if reason == .noVisibleData {
      access.suspend()
      access.activate()
    } else {
      access.continueOnboarding()
    }
    let retry = try #require(access.check)
    #expect(!retry.requestAccess)
    access.finish(.ready, for: retry)
    guard case let .connected(reconnected) = access.phase else {
      Issue.record("Expected a new session.")
      return
    }
    #expect(reconnected !== app)
    #expect(reconnected.today.phase == .loading)
    #expect(reconnected.trends.phase == .loading)
  }

  @Test func `backgrounding invalidates late results and a verified return preserves the current window`() throws {
    let access = HealthAccessViewModel()
    access.activate()
    let stale = try #require(access.check)
    access.suspend()
    access.activate()
    let current = try #require(access.check)
    access.finish(.ready, for: stale)
    #expect(access.check == current)
    guard case .checking = access.phase else {
      Issue.record("An outdated check opened the app.")
      return
    }
    access.finish(.ready, for: current)
    guard case let .connected(app) = access.phase else {
      Issue.record("Expected a verified session.")
      return
    }
    let initialLoadID = app.history.loadID
    access.suspend()
    access.activate()
    try access.finish(.ready, for: #require(access.check))
    guard case let .connected(resumed) = access.phase else {
      Issue.record("Revalidation should keep the existing window.")
      return
    }
    #expect(resumed === app)
    #expect(!resumed.isSuspended)
    #expect(resumed.history.loadID != initialLoadID)
  }
}
