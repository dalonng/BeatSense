@testable import AAGComponents
import AANModels
import Foundation
import Testing

struct TodayReferenceComparisonTests {
  @Test func `oxygen uses fractions and the displayed percent including both limits`() throws {
    let reference = try referenceRange(.bloodOxygen, 95 ... 100)
    let cases: [(Double, HealthReferenceRange.Position)] = [
      (0.949, .below), (0.9494, .below), (0.9495, .within), (0.95, .within), (0.98, .within), (1, .within),
    ]
    for (value, status) in cases {
      let comparison = TodayReferenceComparison(metric: .bloodOxygen, value: value, reference: reference)
      #expect(comparison?.status == status)
      #expect(comparison?.range == .todayBloodOxygenReferenceRange(95, 100))
    }
  }

  @Test func `adult resting range includes both bounds at the displayed precision`() throws {
    let reference = try referenceRange(.respiratoryRate, 12 ... 20)
    let cases: [(Double, HealthReferenceRange.Position)] = [
      (11.9, .below), (11.99, .within), (12, .within), (20, .within), (20.01, .within), (20.1, .above),
    ]
    for (value, status) in cases {
      let comparison = TodayReferenceComparison(metric: .respiratoryRate, value: value, reference: reference)
      #expect(comparison?.status == status)
      #expect(comparison?.range == .todayRespiratoryRateReferenceRange(12, 20))
    }
  }

  @Test func `invalid or unrelated readings have no reference status`() throws {
    let oxygen = try referenceRange(.bloodOxygen, 95 ... 100)
    let breathing = try referenceRange(.respiratoryRate, 12 ... 20)
    for value in [-0.1, 1.0001, 98, .nan, .infinity] {
      #expect(TodayReferenceComparison(metric: .bloodOxygen, value: value, reference: oxygen) == nil)
    }
    for value in [0, -1.0, .nan, .infinity] {
      #expect(TodayReferenceComparison(metric: .respiratoryRate, value: value, reference: breathing) == nil)
    }
    for metric in [TodayHealthMetric.heartRate, .restingHeartRate, .heartRateVariability, .vo2Max] {
      let reference = try referenceRange(metric, 60 ... 100)
      #expect(TodayReferenceComparison(metric: metric, value: 70, reference: reference) == nil)
    }
  }

  @Test func `missing or mismatched references never classify a valid reading`() throws {
    let breathing = try referenceRange(.respiratoryRate, 12 ... 20)
    #expect(TodayReferenceComparison(metric: .bloodOxygen, value: 0.98, reference: nil) == nil)
    #expect(TodayReferenceComparison(metric: .bloodOxygen, value: 0.98, reference: breathing) == nil)
  }

  @Test func `localized ranges and normal status follow the supplied bounds`() throws {
    let profile = try HealthReferenceProfile(ranges: [
      referenceRange(.bloodOxygen, 93 ... 99),
      referenceRange(.respiratoryRate, 11 ... 21),
    ])
    let oxygen = try #require(TodayReferenceComparison(
      metric: .bloodOxygen, value: 0.93, reference: profile[.bloodOxygen]
    ))
    let breathing = try #require(TodayReferenceComparison(
      metric: .respiratoryRate, value: 21, reference: profile[.respiratoryRate]
    ))
    #expect(localized(oxygen.status.label, "zh-Hans") == "正常")
    #expect(localized(breathing.status.label, "zh-Hans") == "正常")
    #expect(localized(oxygen.range, "zh-Hans") == "参考范围 93%–99%")
    #expect(localized(breathing.range, "zh-Hans") == "成人静息参考范围 11–21 次/分")
  }

  @Test(arguments: ["zh-Hans", "zh-Hant", "en", "de", "es", "fr", "ja", "ko"])
  func `about text interpolates both limits with literal percent signs only for oxygen`(language: String) {
    let oxygen = localized(.todayBloodOxygenAboutBody(93, 99), language)
    let breathing = localized(.todayRespiratoryRateAboutBody(11, 21), language)
    let pulse = localized(.todayRestingHeartRateAboutBody(59, 98), language)
    #expect(oxygen.contains("93") && oxygen.contains("99"))
    #expect(oxygen.count(where: { $0 == "%" }) == (["ja", "ko"].contains(language) ? 1 : 2))
    #expect(!oxygen.contains("%%"))
    #expect(breathing.contains("11") && breathing.contains("21") && !breathing.contains("%"))
    #expect(pulse.contains("59") && pulse.contains("98") && !pulse.contains("%"))
  }

  private func localized(_ resource: LocalizedStringResource, _ language: String) -> String {
    var resource = resource
    resource.locale = Locale(identifier: language)
    return String(localized: resource)
  }
}
