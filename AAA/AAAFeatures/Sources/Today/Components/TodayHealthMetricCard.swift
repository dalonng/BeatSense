import AAGComponents
import AANModels
import AAODesignSystem
import SwiftUI

struct TodayHealthMetricCard: View {
  let metrics: [HealthCardMetric]
  let model: TodayViewModel
  let today: DateInterval?

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      ForEach(metrics, id: \.self) { metric in
        if metric != metrics.first {
          Divider()
            .padding(.horizontal, AppPadding.regular)
        }
        let measurement = switch metric {
        case let .measurement(type): model.measurement(for: type)
        case .sleepHeartRate: model.sleepHeartRateMeasurement
        }
        NavigationLink(value: TodayDestination.metric(metric)) {
          TodayHealthMetricRow(metric: metric, measurement: measurement, today: today)
            .padding([.horizontal, .top], AppPadding.regular)
            .padding(.bottom, measurement.isBuildingBaseline ? 0 : AppPadding.regular)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        // Keep the info action separate from the row's navigation and combined VoiceOver label.
        if measurement.isBuildingBaseline {
          BaselineInfoButton(metric: metric)
            .padding(.horizontal, AppPadding.regular)
            .padding(.bottom, AppPadding.tiny)
        }
      }
    }
    .fontDesign(.rounded)
    .frame(maxWidth: .infinity, alignment: .leading)
    .healthCardSurface()
  }
}

private extension TodayViewModel.MeasurementState {
  var isBuildingBaseline: Bool {
    if case let .baselineSample(_, _, assessment) = self {
      return assessment.status == .building
    }
    return false
  }
}
