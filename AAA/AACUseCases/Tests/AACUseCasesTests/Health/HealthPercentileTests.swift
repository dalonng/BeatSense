@testable import AACUseCases
import Testing

@Test func `health percentiles interpolate between observations and include both endpoints`() {
  let observations = [10.0, 20, 40, 50]
  #expect(healthPercentile(0, of: observations) == 10)
  #expect(healthPercentile(0.5, of: observations) == 30)
  #expect(healthPercentile(1, of: observations) == 50)
  #expect(healthPercentile(0.9, of: [12]) == 12)
}

@Test func `health percentiles reject empty samples and invalid fractions`() {
  #expect(healthPercentile(0.5, of: []) == nil)
  for fraction in [-0.1, 1.1, Double.nan, .infinity] {
    #expect(healthPercentile(fraction, of: [10, 20]) == nil)
  }
}
