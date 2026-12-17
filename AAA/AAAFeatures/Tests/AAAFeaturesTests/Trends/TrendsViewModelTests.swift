@testable import AAAFeatures
import AANModels
import Testing

@MainActor
struct TrendsViewModelTests {
  @Test func `only a complete measurement round schedules a local read and sleep is independent`() throws {
    let model = TrendsViewModel()
    model.apply(.readingMeasurements)
    model.apply(.sleepFailed)
    model.apply(.measurement(.heartRate, .empty))
    #expect(model.loadID == nil)
    model.apply(.synchronized([.heartRate]))
    let loadID = try #require(model.loadID)
    model.apply(.sleep(nil))
    #expect(model.loadID == loadID)
    model.apply(.readingMeasurements)
    #expect(model.loadID == nil)
  }

  @Test func `a new measurement round ignores an old refresh without clearing ready content`() async throws {
    let model = TrendsViewModel()
    model.apply(.readingMeasurements)
    model.apply(.synchronized([]))
    let id = try #require(model.loadID)
    model.apply(.readingMeasurements)
    await model.load(id: id)
    #expect(model.loadID == nil)
    #expect(model.isLoading)
    guard case .loading = model.phase else {
      Issue.record("A superseded load changed the phase.")
      return
    }
  }

  @Test func `cancellation leaves a local read pending and failures do not reuse older readings`() async throws {
    let model = TrendsViewModel()
    model.apply(.readingMeasurements)
    model.apply(.synchronized([]))
    let id = try #require(model.loadID)
    let load = Task { await model.load(id: id) }
    load.cancel()
    await load.value
    #expect(model.loadID == id)
    await model.load(id: id)
    guard case let .ready(snapshot) = model.phase else {
      Issue.record("Expected individual metric errors.")
      return
    }
    for metric in TodayHealthMetric.allCases {
      #expect(snapshot.series[metric] == .failed)
    }
    #expect(model.loadID == nil)
    #expect(!model.isLoading)
    model.retryRead()
    #expect(model.loadID == nil)
    #expect(!model.isLoading)
    model.apply(.needsAuthorization)
    guard case .needsConnection = model.phase else {
      Issue.record("Authorization status should replace the previous snapshot.")
      return
    }
  }
}
