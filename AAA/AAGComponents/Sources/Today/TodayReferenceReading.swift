import AANModels
import AAODesignSystem
import SwiftUI

extension HealthReferenceRange.Position {
  var label: LocalizedStringResource {
    switch self {
    case .below: .todayReferenceBelowRange
    case .within: .todayReferenceNormal
    case .above: .todayReferenceAboveRange
    }
  }
}

/// A population reference describes the displayed reading independently of any personal baseline.
struct TodayReferenceComparison {
  let status: HealthReferenceRange.Position
  let range: LocalizedStringResource

  init?(metric: TodayHealthMetric, value: Double, reference: HealthReferenceRange?) {
    guard let reference, reference.metric == metric, let status = reference.position(for: value) else {
      return nil
    }
    self.status = status
    let bounds = reference.bounds
    switch metric {
    case .bloodOxygen:
      range = .todayBloodOxygenReferenceRange(bounds.lowerBound, bounds.upperBound)
    case .respiratoryRate:
      range = .todayRespiratoryRateReferenceRange(bounds.lowerBound, bounds.upperBound)
    case .heartRate, .restingHeartRate, .heartRateVariability, .vo2Max:
      return nil
    }
  }
}

public struct TodayReferenceReading: View {
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.healthReferences) private var healthReferences

  private let metric: TodayHealthMetric
  private let value: Double

  public init(metric: TodayHealthMetric, value: Double) {
    self.metric = metric
    self.value = value
  }

  public var body: some View {
    let reading = TodayMetricValue(metric: metric, value: value, style: .prominent)
      .fixedSize(horizontal: false, vertical: true)
    if let comparison = TodayReferenceComparison(metric: metric, value: value, reference: healthReferences[metric]) {
      let normal = comparison.status == .within
      VStack(alignment: .leading, spacing: AppSpacing.tiny) {
        reading.todayReadingStatus(
          comparison.status.label,
          indicator: normal
            ? ("checkmark", colorScheme.baselineGreen)
            : ("exclamationmark.circle.fill", AppColors.warning.mix(with: AppColors.primaryText, by: 0.2))
        )
        Text(comparison.range)
          .font(.caption)
          .foregroundStyle(AppColors.secondaryText)
          .fixedSize(horizontal: false, vertical: true)
      }
    } else {
      reading
    }
  }
}
