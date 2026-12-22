@testable import AACUseCases
import AANModels
import Foundation
import Testing

struct HealthReferenceTests {
  @Test func `the bundled profile preserves measurement units and separates personal baselines`() async throws {
    let profile = await ResolveHealthReference()()
    let oxygen = try #require(profile[.bloodOxygen])
    #expect(oxygen.source.url.host() == "www.fda.gov")
    #expect(oxygen.bounds == 95 ... 100)
    #expect(oxygen.position(for: 0.9494) == .below)
    #expect(oxygen.position(for: 0.9495) == .within)
    #expect(oxygen.position(for: 1) == .within)
    #expect(oxygen.position(for: 95) == nil)

    let breathing = try #require(profile[.respiratoryRate])
    #expect(breathing.source.url.host() == "medlineplus.gov")
    #expect(breathing.bounds == 12 ... 20)
    #expect(breathing.position(for: 20.01) == .within)
    #expect(breathing.position(for: 20.1) == .above)

    let resting = try #require(profile[.restingHeartRate])
    #expect(resting.source.url.host() == "www.heart.org")
    #expect(resting.bounds == 60 ... 100)
    #expect(resting.position(for: 72) == nil)
    #expect(profile[.heartRate] == nil)
    #expect(profile[.heartRateVariability] == nil)
    #expect(profile[.vo2Max] == nil)
  }

  @Test func `a revised document drives both range and comparison`() throws {
    let document = try Self.decode(Self.oxygen)
    let range = try document.measurement(for: .bloodOxygen)
    #expect(range.source.version == 2)
    #expect(range.bounds == 93 ... 98)
    #expect(range.position(for: 0.94) == .within)
    #expect(range.position(for: 0.99) == .above)
    #expect(throws: HealthReferenceDocument.ValidationError.unexpectedMetric) {
      try document.measurement(for: .respiratoryRate)
    }
  }

  @Test(arguments: [
    (#""schemaVersion": 1"#, #""schemaVersion": 2"#),
    (#""version": 2"#, #""version": 0"#),
    ("https://", "http://"),
    ("https://", "https://user@"),
    ("percent", "fraction"),
    ("93", "99"),
    ("98", "101"),
  ])
  func `invalid metadata or bounds cannot publish a measurement`(original: String, replacement: String) throws {
    let document = try Self.decode(Self.oxygen.replacing(original, with: replacement))
    #expect(throws: HealthReferenceDocument.ValidationError.self) {
      try document.measurement(for: .bloodOxygen)
    }
  }

  @Test(arguments: [
    (#""minAge": 1,"#, #""minAge": 2,"#),
    (#""maxAge": 11"#, #""maxAge": 12"#),
    (#""minAge": 2"#, #""minAge": 2, "maxAge": 3"#),
    (#""adultDefault": true"#, #""adultDefault": false"#),
    (#""minAge": 2"#, #""minAge": 2, "adultDefault": true"#),
    (#""upper": 9"#, #""upper": 25"#),
  ])
  func `an incomplete or ambiguous age table is rejected as a whole`(original: String, replacement: String) throws {
    let document = try Self.decode(Self.sleep.replacing(original, with: replacement))
    #expect(throws: HealthReferenceDocument.ValidationError.self) {
      try document.sleepRecommendations()
    }
  }

  private static func decode(_ json: String) throws -> HealthReferenceDocument {
    try JSONDecoder().decode(HealthReferenceDocument.self, from: Data(json.utf8))
  }

  private static let oxygen = """
  {
    "schemaVersion": 1, "version": 2, "sourceURL": "https://example.org",
    "metric": "bloodOxygen", "unit": "percent", "range": { "lower": 93, "upper": 98 }
  }
  """

  private static let sleep = """
  {
    "schemaVersion": 1, "version": 1, "sourceURL": "https://example.org",
    "metric": "sleepDuration", "unit": "hours",
    "ageGroups": [
      { "ageUnit": "months", "minAge": 0, "maxAge": 11, "hours": { "lower": 10, "upper": 12 } },
      { "ageUnit": "years", "minAge": 1, "maxAge": 1, "hours": { "lower": 8, "upper": 9 }, "adultDefault": true },
      { "ageUnit": "years", "minAge": 2, "hours": { "lower": 7, "upper": 8 } }
    ]
  }
  """
}
