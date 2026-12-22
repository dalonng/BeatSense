@testable import AAGComponents
import AANModels
import Foundation
import Testing

struct TodayReferenceComparisonTests {
  @Test func `oxygen uses fractions and the displayed percent including both limits`() {
    let cases: [(Double, TodayReferenceComparison.Status)] = [
      (0.949, .below), (0.9494, .below), (0.9495, .normal), (0.95, .normal), (0.98, .normal), (1, .normal),
    ]
    for (value, status) in cases {
      let comparison = TodayReferenceComparison(metric: .bloodOxygen, value: value)
      #expect(comparison?.status == status)
      #expect(comparison?.range == .todayBloodOxygenReferenceRange(95, 100))
    }
  }

  @Test func `adult resting range includes both bounds at the displayed precision`() {
    let cases: [(Double, TodayReferenceComparison.Status)] = [
      (11.9, .below), (11.99, .normal), (12, .normal), (20, .normal), (20.01, .normal), (20.1, .above),
    ]
    for (value, status) in cases {
      let comparison = TodayReferenceComparison(metric: .respiratoryRate, value: value)
      #expect(comparison?.status == status)
      #expect(comparison?.range == .todayRespiratoryRateReferenceRange(12, 20))
    }
  }

  @Test func `invalid or unrelated readings have no reference status`() {
    for value in [-0.1, 1.0001, 98, .nan, .infinity] {
      #expect(TodayReferenceComparison(metric: .bloodOxygen, value: value) == nil)
    }
    for value in [0, -1.0, .nan, .infinity] {
      #expect(TodayReferenceComparison(metric: .respiratoryRate, value: value) == nil)
    }
    for metric in [TodayHealthMetric.heartRate, .restingHeartRate, .heartRateVariability, .vo2Max] {
      #expect(TodayReferenceComparison(metric: metric, value: 70) == nil)
    }
  }

  @Test func `localized ranges show units and a plain normal status in Chinese`() throws {
    func localized(_ resource: LocalizedStringResource) -> String {
      var resource = resource
      resource.locale = Locale(identifier: "zh-Hans")
      return String(localized: resource)
    }
    let oxygen = try #require(TodayReferenceComparison(metric: .bloodOxygen, value: 0.95))
    let breathing = try #require(TodayReferenceComparison(metric: .respiratoryRate, value: 12))
    #expect(localized(oxygen.status.label) == "正常")
    #expect(localized(breathing.status.label) == "正常")
    #expect(localized(oxygen.range) == "参考范围 95%–100%")
    #expect(localized(breathing.range) == "成人静息参考范围 12–20 次/分")
  }
}
