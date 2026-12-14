@testable import AAAFeatures
import AARFoundation
import Testing

@MainActor
struct HealthRefreshCoordinatorTests {
  @Test func `only the last foreground notification triggers a new synchronization`() async throws {
    let app = AppViewModel(launchManager: LaunchManager(syncTasks: []))
    let history = app.history
    #expect(history.isLoading)
    #expect(app.today.refresh === history)
    history.suspend()
    history.apply(.readingMeasurements)
    let original = history.loadID
    history.receiveHealthChange()
    let earlier = try #require(history.healthChangeID)
    history.receiveHealthChange()
    let latest = try #require(history.healthChangeID)
    await history.refreshAfterHealthChange(id: earlier, debounce: .zero)
    #expect(history.loadID == original)
    await history.refreshAfterHealthChange(id: latest, debounce: .zero)
    #expect(history.loadID != original)
    #expect(history.healthChangeID == nil)
    await app.refresh(id: original)
    #expect(history.isLoading)
  }

  @Test func `suspending the scene or losing access discards delayed refreshes`() {
    let history = HealthRefreshCoordinator(launchManager: LaunchManager(syncTasks: []))
    history.apply(.readingMeasurements)
    history.receiveHealthChange()
    history.apply(.needsAuthorization)
    #expect(!history.canObserveHealthChanges)
    #expect(history.healthChangeID == nil)
    history.apply(.readingMeasurements)
    history.receiveHealthChange()
    history.suspend()
    #expect(!history.isLoading)
    #expect(history.healthChangeID == nil)
    #expect(!history.canObserveHealthChanges)
    let previous = history.loadID
    history.revalidate()
    #expect(history.isLoading)
    #expect(history.loadID != previous)
  }
}
