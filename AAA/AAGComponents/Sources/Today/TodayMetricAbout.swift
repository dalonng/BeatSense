import AANModels
import SwiftUI

public struct TodayMetricAbout: View {
  @Environment(\.healthReferences) private var healthReferences

  private let metric: HealthCardMetric
  private let title: LocalizedStringResource

  public init(metric: HealthCardMetric, title: LocalizedStringResource) {
    self.metric = metric
    self.title = title
  }

  public var body: some View {
    switch metric {
    case .measurement(.restingHeartRate):
      referenceCard(
        LocalizedStringResource.todayRestingHeartRateAboutBody,
        sourceTitle: .todayRestingHeartRateAboutSource
      )
    case .sleepHeartRate:
      card(
        .todaySleepHeartRateAboutBody,
        source: URL(string: "https://www.nhlbi.nih.gov/health/sleep/why-sleep-important"),
        sourceTitle: .todaySleepHeartRateAboutSource
      )
    case .measurement(.heartRateVariability):
      card(
        .todayHeartRateVariabilityAboutBody,
        source: URL(string: "https://my.clevelandclinic.org/health/diagnostics/21773-heart-rate-variability-hrv"),
        sourceTitle: .todayHeartRateVariabilityAboutSource
      )
    case .measurement(.bloodOxygen):
      referenceCard(
        LocalizedStringResource.todayBloodOxygenAboutBody,
        sourceTitle: .todayBloodOxygenAboutSource
      )
    case .measurement(.respiratoryRate):
      referenceCard(
        LocalizedStringResource.todayRespiratoryRateAboutBody,
        sourceTitle: .todayRespiratoryRateAboutSource
      )
    case .measurement(.heartRate):
      TodayHeartRateAbout()
    case .measurement(.vo2Max):
      card(
        .todayFitnessAboutBody,
        source: URL(string: "https://support.apple.com/en-us/108790"),
        sourceTitle: .todayFitnessAboutSource
      )
    }
  }

  @ViewBuilder private func referenceCard(
    _ text: (Int, Int) -> LocalizedStringResource,
    sourceTitle: LocalizedStringResource
  ) -> some View {
    if let reference = healthReferences[metric.valueMetric] {
      let bounds = reference.bounds
      card(text(bounds.lowerBound, bounds.upperBound), source: reference.source.url, sourceTitle: sourceTitle)
    }
  }

  private func card(
    _ text: LocalizedStringResource,
    source: URL?,
    sourceTitle: LocalizedStringResource
  ) -> some View {
    HealthAboutCard(title: title, source: source, sourceTitle: sourceTitle) {
      Text(text)
        .fixedSize(horizontal: false, vertical: true)
    }
  }
}
