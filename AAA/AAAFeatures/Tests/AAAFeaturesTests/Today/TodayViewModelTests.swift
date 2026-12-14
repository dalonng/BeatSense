@testable import AAAFeatures
import AACUseCases
import AANModels
import AARFoundation
import Foundation
import Testing

@MainActor
struct TodayViewModelTests {
  private func makeModel() -> TodayViewModel {
    TodayViewModel(launchManager: LaunchManager(syncTasks: []))
  }

  @Test func `each window keeps its own Today model across repeated accesses`() {
    let launchManager = LaunchManager(syncTasks: [])
    let firstWindow = AppViewModel(launchManager: launchManager)
    let secondWindow = AppViewModel(launchManager: launchManager)
    let today = firstWindow.today
    today.apply(.needsAuthorization)

    #expect(firstWindow.today === today)
    #expect(firstWindow.today.phase == .needsConnection)
    #expect(secondWindow.today !== today)
    #expect(secondWindow.today.phase == .loading)
  }

  @Test func `a metric failure or missing sleep leaves the other cards visible`() {
    let model = makeModel()
    let date = Date.now
    model.apply(.readingMeasurements)
    model.apply(.measurement(.bloodOxygen, .bloodOxygen(.init(saturation: 0.97, date: date))))
    model.apply(.measurement(.heartRate, .empty))
    model.apply(.measurement(.respiratoryRate, .failed))
    model.apply(.sleepNeedsAuthorization)

    #expect(model.phase == .ready)
    #expect(model.sleepState == .needsConnection)
    #expect(model.measurement(for: .bloodOxygen) == .sample(value: 0.97, date: date))
    #expect(model.measurement(for: .heartRate) == .empty)
    #expect(model.measurement(for: .respiratoryRate) == .failed)
    #expect(model.refreshID(for: .respiratoryRate) == nil)
    #expect(model.refreshID(for: .bloodOxygen) == model.loadID)
    model.apply(.sleepFailed)
    #expect(model.sleepState == .failed)
    model.apply(.sleep(nil))
    #expect(model.sleepState == .empty)
    #expect(model.measurement(for: .bloodOxygen) == .sample(value: 0.97, date: date))
  }

  @Test func `a stage correction updates the chart even when the sleep summary is unchanged`() throws {
    let model = makeModel()
    model.apply(.readingMeasurements)
    let first = DateInterval(start: Date(timeIntervalSinceReferenceDate: 0), duration: 3600)
    let second = DateInterval(start: first.end, duration: 3600)
    let night = try #require(SleepSession(stages: [
      SleepSample(interval: first, state: .deep), SleepSample(interval: second, state: .core),
    ]))
    let corrected = try #require(SleepSession(stages: [
      SleepSample(interval: first, state: .core), SleepSample(interval: second, state: .deep),
    ]))
    #expect(night.summary == corrected.summary)
    model.apply(.sleep(night))
    #expect(model.sleepState == .session(night))
    model.apply(.sleep(corrected))
    #expect(model.sleepState == .session(corrected))
    model.hideReadings()
    #expect(model.sleepState == .loading)
    model.apply(.sleep(corrected))
    model.apply(.sleep(nil))
    #expect(model.sleepState == .empty)
  }

  @Test func `revalidation refreshes charts even when a card value is unchanged`() {
    let model = makeModel()
    let reading = RefreshTodayHealth.Update.measurement(.bloodOxygen, .bloodOxygen(.init(saturation: 0.97, date: .now)))
    model.apply(.readingMeasurements)
    model.apply(reading)
    let original = model.refreshID(for: .bloodOxygen)
    let card = model.measurement(for: .bloodOxygen)
    model.revalidateReadings()
    #expect(model.measurement(for: .bloodOxygen) == .loading)
    #expect(model.refreshID(for: .bloodOxygen) == nil)
    model.apply(reading)
    #expect(model.measurement(for: .bloodOxygen) == card)
    #expect(model.refreshID(for: .bloodOxygen) != original)
    model.hideReadings()
    #expect(model.measurement(for: .bloodOxygen) == .loading)
    #expect(model.refreshID(for: .bloodOxygen) == nil)
    #expect(!model.isLoading)
  }

  @Test func `only the latest foreground notification schedules a refresh`() async throws {
    let model = makeModel()
    model.hideReadings()
    model.apply(.readingMeasurements)
    let originalID = model.loadID
    model.receiveHealthChange()
    let earlier = try #require(model.healthChangeID)
    model.receiveHealthChange()
    let latest = try #require(model.healthChangeID)
    await model.refreshAfterHealthChange(id: earlier, debounce: .zero)
    #expect(model.loadID == originalID)
    await model.refreshAfterHealthChange(id: latest, debounce: .zero)
    #expect(model.loadID != originalID)
    #expect(model.healthChangeID == nil)
    await model.load(id: originalID)
    #expect(model.isLoading)
  }

  @Test func `authorization loss clears visible readings`() {
    let model = makeModel()
    model.apply(.readingMeasurements)
    model.apply(.measurement(.bloodOxygen, .bloodOxygen(.init(saturation: 0.97, date: .now))))
    model.apply(.needsAuthorization)
    #expect(model.phase == .needsConnection)
    #expect(!model.canObserveHealthChanges)
    #expect(model.measurement(for: .bloodOxygen) == .loading)
    #expect(model.refreshID(for: .bloodOxygen) == nil)
  }
}
