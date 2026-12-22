import AAGComponents
import AANModels
import AARFoundation
import SwiftUI

enum HealthInsight: Hashable, CaseIterable {
  case heartRate, heartRateVariability, bloodOxygen
  case sleep, recovery, activity

  struct Article {
    let topic: LocalizedStringResource
    let symbol: String
    let tint: Color
    let title: LocalizedStringResource
    let summary: LocalizedStringResource
    let explanation: LocalizedStringResource
    let tip: LocalizedStringResource
    let caution: LocalizedStringResource
    let sources: [Source]
  }

  struct Source {
    let title: LocalizedStringResource
    let url: URL
  }

  var article: Article {
    switch self {
    case .heartRate:
      Article(
        topic: .todayHealthHeartRate,
        symbol: TodayHealthMetric.heartRate.titleSystemImage, tint: TodayHealthMetric.heartRate.tintColor,
        title: .insightsHeartTitle, summary: .insightsHeartSummary,
        explanation: .insightsHeartExplanation, tip: .insightsHeartTip, caution: .insightsHeartCaution,
        sources: [
          Source(
            title: .insightsHeartSource,
            url: #url(
              "https://www.heart.org/en/health-topics/high-blood-pressure/the-facts-about-high-blood-pressure/all-about-heart-rate-pulse"
            )
          ),
        ]
      )
    case .heartRateVariability:
      Article(
        topic: .todayHealthHeartRateVariability,
        symbol: TodayHealthMetric.heartRateVariability.titleSystemImage,
        tint: TodayHealthMetric.heartRateVariability.tintColor,
        title: .insightsHrvTitle, summary: .insightsHrvSummary,
        explanation: .insightsHrvExplanation, tip: .insightsHrvTip, caution: .insightsHrvCaution,
        sources: [
          Source(
            title: .insightsHrvSource,
            url: #url("https://my.clevelandclinic.org/health/diagnostics/21773-heart-rate-variability-hrv")
          ),
        ]
      )
    case .bloodOxygen:
      Article(
        topic: .todayHealthBloodOxygen,
        symbol: TodayHealthMetric.bloodOxygen.titleSystemImage, tint: TodayHealthMetric.bloodOxygen.tintColor,
        title: .insightsOxygenTitle, summary: .insightsOxygenSummary,
        explanation: .insightsOxygenExplanation, tip: .insightsOxygenTip, caution: .insightsOxygenCaution,
        sources: [
          Source(
            title: .insightsOxygenSource,
            url: #url("https://www.fda.gov/consumers/consumer-updates/pulse-oximeter-basics")
          ),
          Source(
            title: .insightsBreathlessnessSource,
            url: #url("https://www.nhs.uk/symptoms/shortness-of-breath/")
          ),
        ]
      )
    case .sleep:
      Article(
        topic: .todayHealthSleep, symbol: "bed.double.fill", tint: .teal,
        title: .insightsSleepTitle, summary: .insightsSleepSummary,
        explanation: .insightsSleepExplanation, tip: .insightsSleepTip, caution: .insightsSleepCaution,
        sources: [
          Source(title: .insightsSleepSource, url: #url("https://www.cdc.gov/sleep/about/index.html")),
        ]
      )
    case .recovery:
      Article(
        topic: .insightsRecoveryTopic, symbol: "figure.cooldown", tint: .indigo,
        title: .insightsRecoveryTitle, summary: .insightsRecoverySummary,
        explanation: .insightsRecoveryExplanation, tip: .insightsRecoveryTip, caution: .insightsRecoveryCaution,
        sources: [
          Source(
            title: .insightsRecoverySource,
            url: #url("https://medlineplus.gov/ency/patientinstructions/000807.htm")
          ),
        ]
      )
    case .activity:
      Article(
        topic: .insightsActivityTopic, symbol: "figure.walk", tint: .mint,
        title: .insightsActivityTitle, summary: .insightsActivitySummary,
        explanation: .insightsActivityExplanation, tip: .insightsActivityTip, caution: .insightsActivityCaution,
        sources: [
          Source(
            title: .insightsActivitySource,
            url: #url("https://www.cdc.gov/physical-activity-basics/adding-adults/what-counts.html")
          ),
        ]
      )
    }
  }
}
