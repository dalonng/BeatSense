@testable import AAGComponents
import AANModels
import SwiftUI
import Testing
import UIKit

struct TodayBaselineStatusTests {
  @MainActor
  @Test func `sleep heart rate shares heart rate units but has distinct trend and baseline presentation`() throws {
    let sleep = HealthCardMetric.sleepHeartRate
    let pulse = HealthCardMetric.measurement(.heartRate)
    #expect(sleep.valueMetric == pulse.valueMetric)
    #expect(sleep.usesSleepMedian)
    #expect(sleep.supportsBaseline)
    #expect(!pulse.usesSleepMedian)
    #expect(!pulse.supportsBaseline)
    #expect(sleep.tintColor != pulse.tintColor)
    #expect(UIImage(systemName: sleep.titleSystemImage) != nil)
    let parts = try #require(TodayMetricValue.numberAndUnit(
      metric: sleep.valueMetric, value: 54.5, locale: Locale(identifier: "en")
    ))
    #expect(parts.number == "54.5")
    #expect(parts.unit == "bpm")
  }

  @MainActor
  @Test(arguments: ["zh-Hans", "zh-Hant", "en", "de", "es", "fr", "ja", "ko"])
  func `comparison columns preserve localized numbers and compact units`(language: String) throws {
    let locale = Locale(identifier: language)
    let hrv = try #require(TodayMetricValue.numberAndUnit(metric: .heartRateVariability, value: 79.1, locale: locale))
    #expect(hrv.number == (["de", "es", "fr"].contains(language) ? "79,1" : "79.1"))
    #expect(hrv.unit == "ms")
    let heartRate = try #require(TodayMetricValue.numberAndUnit(metric: .restingHeartRate, value: 54, locale: locale))
    #expect(heartRate.number == "54")
    #expect(heartRate.unit == (["zh-Hans": "次/分钟", "zh-Hant": "次/分鐘", "es": "lpm"][language] ?? "bpm"))
    let fitness = try #require(TodayMetricValue.numberAndUnit(metric: .vo2Max, value: 42, locale: locale))
    #expect(fitness.number == (["de", "es", "fr"].contains(language) ? "42,0" : "42.0"))
    #expect(fitness.unit == "mL/kg/min")
  }

  @Test func `cardio fitness compares the latest reading as a percentage of its personal median`() throws {
    let metric = HealthCardMetric.measurement(.vo2Max)
    #expect(metric.supportsBaseline)
    #expect(!metric.usesSleepMedian)
    #expect(UIImage(systemName: metric.titleSystemImage) != nil)
    #expect(PersonalHealthBaseline.Window.ninetyDays.shortBaselineLabel == nil)
    let locale = Locale(identifier: "en_US")
    let higher = try #require(TodayBaselineStatusView.Difference(42.6 - 40.5, relativeTo: 40.5, locale: locale))
    let lower = try #require(TodayBaselineStatusView.Difference(-2, relativeTo: 40, locale: locale))
    let rounded = try #require(TodayBaselineStatusView.Difference(-0.01, relativeTo: 40, locale: locale))
    #expect(higher.number == "+5.2%")
    #expect(higher.color(for: metric, colorScheme: .light) == ColorScheme.light.baselineGreen)
    #expect(lower.number == "-5%")
    #expect(lower.color(for: metric, colorScheme: .dark) == Color(uiColor: .systemOrange).mix(with: .primary, by: 0.4))
    #expect(rounded.number == "0%")
    #expect(rounded.color(for: metric, colorScheme: .light) == .secondary)
    #expect(TodayBaselineStatusView.Difference(10, relativeTo: 0, locale: locale) == nil)
    #expect(TodayBaselineStatusView.Difference(10, relativeTo: nil, locale: locale) == nil)
  }

  @Test(arguments: [ColorScheme.light, .dark])
  func `resting heart rate and HRV keep the same signs with opposite colors`(scheme: ColorScheme) {
    let locale = Locale(identifier: "zh-Hans")
    let higher = TodayBaselineStatusView.Difference(9.1, locale: locale)
    let lower = TodayBaselineStatusView.Difference(-9.1, locale: locale)
    #expect(higher.number == "+9.1")
    #expect(lower.number == "-9.1")
    let orange = Color(uiColor: .systemOrange).mix(with: .primary, by: 0.4)
    #expect(higher.color(for: .measurement(.restingHeartRate), colorScheme: scheme) == orange)
    #expect(lower.color(for: .measurement(.restingHeartRate), colorScheme: scheme) == scheme.baselineGreen)
    #expect(higher.color(for: .sleepHeartRate, colorScheme: scheme) == orange)
    #expect(lower.color(for: .sleepHeartRate, colorScheme: scheme) == scheme.baselineGreen)
    #expect(higher.color(for: .measurement(.heartRateVariability), colorScheme: scheme) == scheme.baselineGreen)
    #expect(lower.color(for: .measurement(.heartRateVariability), colorScheme: scheme) == orange)
    #expect(TodayBaselineStatusView.Difference(9.1, locale: Locale(identifier: "de")).number == "+9,1")
  }

  @Test(arguments: [-0.05, -0.01, 0, 0.01, 0.05])
  func `differences rounding to zero have no sign and use neutral text`(value: Double) {
    let delta = TodayBaselineStatusView.Difference(value, locale: Locale(identifier: "zh-Hans"))
    #expect(delta.number == "0")
    #expect(delta.color(for: .measurement(.restingHeartRate), colorScheme: .light) == .secondary)
    #expect(delta.color(for: .measurement(.heartRateVariability), colorScheme: .dark) == .secondary)
  }

  @Test(arguments: baselineMetrics)
  func `within range uses a light green checkmark in both appearances`(metric: HealthCardMetric) throws {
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
      _ metric: HealthCardMetric, _ position: TodayBaselineAssessment.Position, symbol: String, color: Color
    ) throws {
      let indicator = try #require(position.indicator(for: metric, colorScheme: scheme))
      #expect(indicator.systemImage == symbol)
      #expect(UIImage(systemName: indicator.systemImage) != nil)
      #expect(indicator.color == color)
    }

    let orange = Color(uiColor: .systemOrange).mix(with: .primary, by: 0.2)
    try check(
      .measurement(.restingHeartRate),
      .belowRange,
      symbol: "arrow.down.circle.fill",
      color: scheme.baselineGreen
    )
    try check(.measurement(.restingHeartRate), .aboveRange, symbol: "exclamationmark.circle.fill", color: orange)
    try check(.sleepHeartRate, .belowRange, symbol: "arrow.down.circle.fill", color: scheme.baselineGreen)
    try check(.sleepHeartRate, .aboveRange, symbol: "exclamationmark.circle.fill", color: orange)
    try check(.measurement(.vo2Max), .belowRange, symbol: "exclamationmark.circle.fill", color: orange)
    try check(.measurement(.vo2Max), .aboveRange, symbol: "arrow.up.circle.fill", color: scheme.baselineGreen)
    try check(.measurement(.heartRateVariability), .belowRange, symbol: "exclamationmark.circle.fill", color: orange)
    try check(
      .measurement(.heartRateVariability),
      .aboveRange,
      symbol: "arrow.up.circle.fill",
      color: scheme.baselineGreen
    )
  }

  @Test(arguments: [TodayHealthMetric.heartRate, .bloodOxygen, .respiratoryRate])
  func `metrics without a personal baseline have no indicator`(metric: TodayHealthMetric) {
    for position in [TodayBaselineAssessment.Position.belowRange, .withinRange, .aboveRange] {
      #expect(position.indicator(for: .measurement(metric), colorScheme: .light) == nil)
    }
  }
}

private let baselineMetrics: [HealthCardMetric] = [
  .measurement(.restingHeartRate),
  .sleepHeartRate,
  .measurement(.heartRateVariability),
  .measurement(.vo2Max),
]
