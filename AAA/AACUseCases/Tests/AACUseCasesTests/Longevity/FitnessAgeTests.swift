@testable import AACUseCases
import AANModels
import Foundation
import Testing

struct FitnessAgeTests {
  @Test func `FRIEND treadmill medians map to rounded decade centers for both cohorts`() {
    #expect(FitnessAge.source?.lastPathComponent == "S0025619621006455")
    let male = [46.5, 39.7, 35.3, 29.2, 24.6, 20.6, 17.6]
    let female = [36.6, 28.3, 25.7, 22.9, 19.6, 17.2, 15.4]
    for index in male.indices {
      let expected = index == 6 ? FitnessAge.atLeast(85) : .years(25 + 10 * index)
      #expect(FitnessAge.estimate(vo2Max: male[index], sex: .male, age: 20) == expected)
      #expect(FitnessAge.estimate(vo2Max: female[index], sex: .female, age: 89) == expected)
    }
  }

  @Test func `estimates interpolate inside the reference and stop at the two display bounds`() {
    #expect(FitnessAge.estimate(vo2Max: 38.6, sex: .male, age: 36) == .years(37))
    #expect(FitnessAge.estimate(vo2Max: 27.0, sex: .female, age: 36) == .years(40))
    #expect(FitnessAge.estimate(vo2Max: 46.6, sex: .male, age: 46) == .atMost(24))
    #expect(FitnessAge.estimate(vo2Max: 17.7, sex: .male, age: 46) == .years(84))
    #expect(FitnessAge.estimate(vo2Max: 14, sex: .female, age: 46) == .atLeast(85))
  }

  @Test func `no estimate outside the study age range or for invalid oxygen uptake`() {
    for age in [19, 90] {
      #expect(FitnessAge.estimate(vo2Max: 35, sex: .male, age: age) == nil)
    }
    for invalid in [-1, 0, Double.infinity, .nan] {
      #expect(FitnessAge.estimate(vo2Max: invalid, sex: .female, age: 40) == nil)
    }
  }

  @Test func `invalid or nonmonotone medians disable interpolation for the complete table`() throws {
    let rows = (2 ... 8).map { decade in
      """
      { "minAge": \(decade * 10), "maxAge": \(decade * 10 + 9), "male": \(60 - decade), "female": \(50 - decade) }
      """
    }
    let json = """
    {
      "schemaVersion": 1, "version": 1, "sourceURL": "https://example.org",
      "metric": "treadmillVO2PeakP50", "unit": "mL/kg/min", "ageGroups": [\(rows.joined(separator: ","))]
    }
    """
    func decode(_ json: String) throws -> FitnessAgeDocument {
      try JSONDecoder().decode(FitnessAgeDocument.self, from: Data(json.utf8))
    }
    #expect(try decode(json).validated().male.count == 7)
    for (original, replacement) in [
      ("https://", "http://"), ("mL/kg/min", "percent"), ("P50", "P90"),
      ("29", "30"), ("57", "58"), ("47", "49"), ("42", "0"),
    ] {
      let document = try decode(json.replacing(original, with: replacement))
      #expect(throws: HealthReferenceDocument.ValidationError.self) {
        try document.validated()
      }
    }
  }
}
