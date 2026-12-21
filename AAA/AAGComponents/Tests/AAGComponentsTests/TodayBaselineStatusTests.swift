@testable import AAGComponents
import AANModels
import SwiftUI
import Testing
import UIKit

struct TodayBaselineStatusTests {
  @MainActor
  @Test(arguments: ["zh-Hans", "en", "de", "es", "fr", "ja"])
  func `comparison columns preserve localized numbers and compact units`(language: String) throws {
    let locale = Locale(identifier: language)
    let hrv = try #require(TodayMetricValue.numberAndUnit(metric: .heartRateVariability, value: 79.1, locale: locale))
    #expect(hrv.number == (["de", "es", "fr"].contains(language) ? "79,1" : "79.1"))
    #expect(hrv.unit == "ms")
    let heartRate = try #require(TodayMetricValue.numberAndUnit(metric: .restingHeartRate, value: 54, locale: locale))
    #expect(heartRate.number == "54")
    #expect(heartRate.unit == (["zh-Hans": "次/分钟", "es": "lpm"][language] ?? "bpm"))
  }

  @Test(arguments: [ColorScheme.light, .dark])
  func `resting heart rate and HRV keep the same signs with opposite colors`(scheme: ColorScheme) {
    let locale = Locale(identifier: "zh-Hans")
    let higher = TodayBaselineStatusView.Difference(9.1, locale: locale)
    let lower = TodayBaselineStatusView.Difference(-9.1, locale: locale)
    #expect(higher.number == "+9.1")
    #expect(lower.number == "-9.1")
    let orange = Color(uiColor: .systemOrange).mix(with: .primary, by: 0.4)
    #expect(higher.color(for: .restingHeartRate, colorScheme: scheme) == orange)
    #expect(lower.color(for: .restingHeartRate, colorScheme: scheme) == scheme.baselineGreen)
    #expect(higher.color(for: .heartRateVariability, colorScheme: scheme) == scheme.baselineGreen)
    #expect(lower.color(for: .heartRateVariability, colorScheme: scheme) == orange)
    #expect(TodayBaselineStatusView.Difference(9.1, locale: Locale(identifier: "de")).number == "+9,1")
  }

  @Test(arguments: [-0.05, -0.01, 0, 0.01, 0.05])
  func `differences rounding to zero have no sign and use neutral text`(value: Double) {
    let delta = TodayBaselineStatusView.Difference(value, locale: Locale(identifier: "zh-Hans"))
    #expect(delta.number == "0")
    #expect(delta.color(for: .restingHeartRate, colorScheme: .light) == .secondary)
    #expect(delta.color(for: .heartRateVariability, colorScheme: .dark) == .secondary)
  }

  @Test(arguments: [TodayHealthMetric.restingHeartRate, .heartRateVariability])
  func `within range uses a light green checkmark in both appearances`(metric: TodayHealthMetric) throws {
    let position = TodayBaselineAssessment.Position.withinRange
    let light = try #require(position.indicator(for: metric, colorScheme: .light))
    let dark = try #require(position.indicator(for: metric, colorScheme: .dark))
    let green = Color(uiColor: .systemGreen)
    #expect(light.systemImage == "checkmark")
    #expect(dark.systemImage == light.systemImage)
    #expect(UIImage(systemName: light.systemImage) != nil)
    #expect(light.color == green)
    #expect(dark.color == green.mix(with: .primary, by: 0.3))
  }

  @Test(arguments: [ColorScheme.light, .dark])
  func `resting heart rate and HRV use opposite directions outside the usual range`(scheme: ColorScheme) throws {
    func check(
      _ metric: TodayHealthMetric, _ position: TodayBaselineAssessment.Position, symbol: String, color: Color
    ) throws {
      let indicator = try #require(position.indicator(for: metric, colorScheme: scheme))
      #expect(indicator.systemImage == symbol)
      #expect(UIImage(systemName: indicator.systemImage) != nil)
      #expect(indicator.color == color)
    }

    let orange = Color(uiColor: .systemOrange).mix(with: .primary, by: 0.2)
    try check(.restingHeartRate, .belowRange, symbol: "arrow.down.circle.fill", color: scheme.baselineGreen)
    try check(.restingHeartRate, .aboveRange, symbol: "exclamationmark.circle.fill", color: orange)
    try check(.heartRateVariability, .belowRange, symbol: "exclamationmark.circle.fill", color: orange)
    try check(.heartRateVariability, .aboveRange, symbol: "arrow.up.circle.fill", color: scheme.baselineGreen)
  }

  @Test(arguments: [TodayHealthMetric.heartRate, .bloodOxygen, .respiratoryRate])
  func `metrics without a personal baseline have no indicator`(metric: TodayHealthMetric) {
    for position in [TodayBaselineAssessment.Position.belowRange, .withinRange, .aboveRange] {
      #expect(position.indicator(for: metric, colorScheme: .light) == nil)
    }
  }
}
