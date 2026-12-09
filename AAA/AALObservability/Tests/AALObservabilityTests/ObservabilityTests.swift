@testable import AALObservability
import Testing

@MainActor
@Test func `starting without a configured token leaves telemetry unavailable`() throws {
  try #require(ObservabilityConfiguration.productionClientToken?.isEmpty != false)
  #expect(Observability.startLogging() == nil)
  Observability.start()

  #expect(Observability.logger == nil)
  #expect(Observability.metrics == nil)
  #expect(Observability.events == nil)
}
