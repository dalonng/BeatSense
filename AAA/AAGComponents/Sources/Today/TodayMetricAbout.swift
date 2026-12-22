import AANModels
import SwiftUI

public struct TodayMetricAbout: View {
  private let metric: HealthCardMetric
  private let title: LocalizedStringResource

  public init(metric: HealthCardMetric, title: LocalizedStringResource) {
    self.metric = metric
    self.title = title
  }

  public var body: some View {
    switch metric {
    case .measurement(.restingHeartRate):
      card(
        .todayRestingHeartRateAboutBody,
        source: "https://www.heart.org/en/healthy-living/exercise-and-physical-activity/fitness-basics/target-heart-rates",
        sourceTitle: .todayRestingHeartRateAboutSource
      )
    case .sleepHeartRate:
      card(
        .todaySleepHeartRateAboutBody,
        source: "https://www.nhlbi.nih.gov/health/sleep/why-sleep-important",
        sourceTitle: .todaySleepHeartRateAboutSource
      )
    case .measurement(.heartRateVariability):
      card(
        .todayHeartRateVariabilityAboutBody,
        source: "https://my.clevelandclinic.org/health/diagnostics/21773-heart-rate-variability-hrv",
        sourceTitle: .todayHeartRateVariabilityAboutSource
      )
    case .measurement(.bloodOxygen):
      card(
        .todayBloodOxygenAboutBody,
        source: "https://www.fda.gov/consumers/consumer-updates/pulse-oximeter-basics",
        sourceTitle: .todayBloodOxygenAboutSource
      )
    case .measurement(.respiratoryRate):
      card(
        .todayRespiratoryRateAboutBody,
        source: "https://medlineplus.gov/ency/article/007198.htm",
        sourceTitle: .todayRespiratoryRateAboutSource
      )
    case .measurement(.heartRate):
      TodayHeartRateAbout()
    case .measurement(.vo2Max):
      card(
        .todayFitnessAboutBody,
        source: "https://support.apple.com/en-us/108790",
        sourceTitle: .todayFitnessAboutSource
      )
    }
  }

  private func card(
    _ text: LocalizedStringResource,
    source: String,
    sourceTitle: LocalizedStringResource
  ) -> some View {
    HealthAboutCard(title: title, source: URL(string: source), sourceTitle: sourceTitle) {
      Text(text)
        .fixedSize(horizontal: false, vertical: true)
    }
  }
}
