@testable import AAAFeatures
import AANModels
import AARFoundation
import Testing

@MainActor
struct HealthRefreshCoordinatorTests {
  @Test func `a preview reveals Today while live readings are still loading`() {
    let app = AppViewModel(launchManager: LaunchManager(syncTasks: []))
    #expect(app.showsLaunchScreen)
    app.activate()
    #expect(app.showsLaunchScreen)
    app.today.apply(.snapshot(.init(readings: [.heartRate: .empty], sleep: nil)))
    #expect(!app.showsLaunchScreen)
    #expect(app.history.isLoading)
  }

  @Test func `a cache miss reveals live cards or an access or error state`() {
    let app = AppViewModel(launchManager: LaunchManager(syncTasks: []))
    app.today.apply(.readingMeasurements)
    #expect(!app.showsLaunchScreen)

    let firstRun = AppViewModel(launchManager: LaunchManager(syncTasks: []))
    firstRun.today.apply(.needsAuthorization)
    #expect(!firstRun.showsLaunchScreen)

    let failure = AppViewModel(launchManager: LaunchManager(syncTasks: []))
    failure.today.apply(.failed)
    #expect(!failure.showsLaunchScreen)
  }

  @Test func `backgrounding before the first result never replays the launch screen`() {
    let app = AppViewModel(launchManager: LaunchManager(syncTasks: []))
    app.activate()
    app.suspend()
    #expect(!app.showsLaunchScreen)
    app.activate()
    #expect(app.history.isLoading)
    #expect(app.today.phase == .loading)
    #expect(!app.showsLaunchScreen)
  }

  @Test func `first activation preserves the initial task while later activations revalidate without clearing cards`() {
    let app = AppViewModel(launchManager: LaunchManager(syncTasks: []))
    let initial = app.history.loadID
    #expect(app.history.showsRefreshIndicator)
    app.today.apply(.readingMeasurements)
    app.today.apply(.measurement(.heartRate, .empty))
    app.activate()
    #expect(app.history.loadID == initial)
    #expect(app.today.measurement(for: .heartRate) == .empty)
    app.activate()
    let revalidated = app.history.loadID
    #expect(revalidated != initial)
    #expect(app.today.measurement(for: .heartRate) == .empty)
    #expect(!app.history.showsRefreshIndicator)
    app.suspend()
    #expect(app.isSuspended)
    #expect(!app.history.isLoading)
    #expect(app.today.measurement(for: .heartRate) == .empty)
    app.activate()
    #expect(!app.isSuspended)
    #expect(app.history.loadID != revalidated)
    #expect(app.history.isLoading)
    #expect(!app.history.showsRefreshIndicator)
    #expect(app.today.measurement(for: .heartRate) == .empty)
  }

  @Test func `only the last foreground notification triggers a new synchronization`() async throws {
    let app = AppViewModel(launchManager: LaunchManager(syncTasks: []))
    let history = app.history
    #expect(history.isLoading)
    #expect(app.today.refresh === history)
    history.suspend()
    history.apply(.readingMeasurements)
    let original = history.loadID
    history.receiveHealthChange([.measurement(.heartRate)])
    let earlier = try #require(history.healthChangeID)
    history.receiveHealthChange([.sleep, .measurement(.bloodOxygen)])
    let latest = try #require(history.healthChangeID)
    await history.refreshAfterHealthChange(id: earlier, debounce: .zero)
    #expect(history.loadID == original)
    await history.refreshAfterHealthChange(id: latest, debounce: .zero)
    #expect(history.loadID != original)
    #expect(history.pendingRequest == .changes([.measurement(.heartRate), .sleep, .measurement(.bloodOxygen)]))
    #expect(history.healthChangeID == nil)
    await app.refresh(id: original)
    #expect(history.isLoading)
  }

  @Test func `suspending the scene or losing access discards delayed refreshes`() {
    let history = HealthRefreshCoordinator(launchManager: LaunchManager(syncTasks: []))
    history.apply(.readingMeasurements)
    history.receiveHealthChange([.measurement(.heartRate)])
    history.apply(.needsAuthorization)
    #expect(!history.canObserveHealthChanges)
    #expect(history.healthChangeID == nil)
    history.apply(.readingMeasurements)
    history.receiveHealthChange([.measurement(.heartRate)])
    history.suspend()
    #expect(!history.isLoading)
    #expect(history.healthChangeID == nil)
    #expect(!history.canObserveHealthChanges)
    let previous = history.loadID
    history.revalidate()
    #expect(history.isLoading)
    #expect(history.loadID != previous)
  }

  @Test func `initial observer callbacks during an in-flight refresh are absorbed while real changes pass through`() {
    var filter = HealthChangeDeliveryFilter()
    filter.beginObservation()
    filter.beginRefresh(for: .automatic)

    let allTypes = Set(TodayHealthMetric.allCases.map(HealthChange.measurement)).union([.sleep])
    #expect(filter.actionableChanges(from: allTypes, canObserve: true).isEmpty)

    // A second delivery for the same type during the same refresh represents a genuine new change.
    #expect(filter.actionableChanges(from: [.measurement(.heartRate)], canObserve: true) == [.measurement(.heartRate)])
  }

  @Test func `a previously empty type still triggers a refresh when its first sample arrives later`() {
    var filter = HealthChangeDeliveryFilter()
    filter.beginObservation()
    filter.beginRefresh(for: .automatic)

    // Heart rate had data and sent an initial callback; blood oxygen was empty and sent nothing.
    #expect(filter.actionableChanges(from: [.measurement(.heartRate)], canObserve: true).isEmpty)

    // Blood oxygen finishes reading empty while the rest of the refresh is still running.
    filter.complete(.measurement(.bloodOxygen))
    #expect(
      filter.actionableChanges(from: [.measurement(.bloodOxygen)], canObserve: true) == [.measurement(.bloodOxygen)]
    )

    // After the refresh ends, sleep also receives its first ever sample and must not be dropped.
    filter.endRefresh()
    #expect(filter.actionableChanges(from: [.sleep], canObserve: true) == [.sleep])
  }

  @Test func `an early observer callback before observation starts marks the type settled`() {
    var filter = HealthChangeDeliveryFilter()
    filter.beginObservation()
    filter.beginRefresh(for: .automatic)

    // Initial callback arrives while the snapshot preview is still being read (canObserve == false).
    #expect(filter.actionableChanges(from: [.measurement(.heartRate)], canObserve: false).isEmpty)

    // A later callback while still in flight is now a real change and must be preserved.
    #expect(filter.actionableChanges(from: [.measurement(.heartRate)], canObserve: true) == [.measurement(.heartRate)])

    // Re-registering observers on reactivation absorbs the new session's baseline callback again.
    filter.beginObservation()
    filter.beginRefresh(for: .automatic)
    #expect(filter.actionableChanges(from: [.measurement(.heartRate)], canObserve: true).isEmpty)
  }
}
