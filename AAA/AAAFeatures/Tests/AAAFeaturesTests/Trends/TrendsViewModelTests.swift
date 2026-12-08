@testable import AAAFeatures
import AAKHealthKit
import Dependencies
import Testing

@MainActor
struct TrendsViewModelTests {
  private func makeModel() -> TrendsViewModel {
    withDependencies {
      $0.appleHealthClient = AppleHealthClient()
    } operation: {
      TrendsViewModel()
    }
  }

  @Test func `rechecks an unanswered connection when the tab appears`() {
    #expect(TrendsViewModel.Phase.needsConnection.rechecksAccessOnAppearance)
    #expect(!TrendsViewModel.Phase.loading.rechecksAccessOnAppearance)
    #expect(!TrendsViewModel.Phase.failed.rechecksAccessOnAppearance)
  }

  @Test func `sample changes reuse a pending load and queue one follow-up during a read`() async throws {
    let model = makeModel()
    let initial = try #require(model.loadID)
    model.receiveHealthChange()
    #expect(model.loadID == initial)

    let load = Task.immediate { await model.load(id: initial) }
    model.receiveHealthChange()
    model.receiveHealthChange()
    #expect(model.loadID == initial)
    await load.value

    let followUp = try #require(model.loadID)
    #expect(followUp != initial)
    model.receiveHealthChange()
    #expect(model.loadID == followUp)
    await model.load(id: followUp)
    #expect(model.loadID == nil)
  }

  @Test func `hiding a window invalidates its outstanding refresh`() async throws {
    let model = makeModel()
    let initial = try #require(model.loadID)
    let load = Task.immediate { await model.load(id: initial) }
    model.receiveHealthChange()
    model.hideReadings()
    let pending = try #require(model.loadID)
    #expect(pending != initial)

    await load.value

    #expect(model.loadID == pending)
    #expect(model.isLoading)
    guard case .loading = model.phase else {
      Issue.record("A superseded load changed the phase.")
      return
    }
  }

  @Test func `a cancelled load stays pending for the next appearance`() async throws {
    let model = makeModel()
    let pending = try #require(model.loadID)
    let load = Task { await model.load(id: pending) }
    load.cancel()
    await load.value

    #expect(model.loadID == pending)
    #expect(model.isLoading)
  }
}
