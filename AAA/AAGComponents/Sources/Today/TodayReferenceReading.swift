import AANModels
import AAODesignSystem
import SwiftUI

/// A population reference describes the displayed reading independently of any personal baseline.
struct TodayReferenceComparison {
  enum Status {
    case below, normal, above

    var label: LocalizedStringResource {
      switch self {
      case .below: .todayReferenceBelowRange
      case .normal: .todayReferenceNormal
      case .above: .todayReferenceAboveRange
      }
    }
  }

  static let respiratoryRate = 12 ... 20
  private static let bloodOxygenPercent = 95 ... 100

  let status: Status
  let range: LocalizedStringResource

  init?(metric: TodayHealthMetric, value: Double) {
    guard metric.isValidMeasurementValue(value) else {
      return nil
    }
    let bounds: ClosedRange<Int>
    let tenths: Double
    // Match TodayMetricValue's displayed precision. Oxygen arrives as a fraction, not a percentage.
    switch metric {
    case .bloodOxygen:
      bounds = Self.bloodOxygenPercent
      tenths = (value * 1000).rounded(.toNearestOrEven)
      range = .todayBloodOxygenReferenceRange(bounds.lowerBound, bounds.upperBound)
    case .respiratoryRate:
      bounds = Self.respiratoryRate
      tenths = (value * 10).rounded(.toNearestOrEven)
      range = .todayRespiratoryRateReferenceRange(bounds.lowerBound, bounds.upperBound)
    case .heartRate, .restingHeartRate, .heartRateVariability, .vo2Max:
      return nil
    }
    if tenths < Double(bounds.lowerBound * 10) {
      status = .below
    } else if tenths > Double(bounds.upperBound * 10) {
      status = .above
    } else {
      status = .normal
    }
  }
}

public struct TodayReferenceReading: View {
  @Environment(\.colorScheme) private var colorScheme

  private let metric: TodayHealthMetric
  private let value: Double

  public init(metric: TodayHealthMetric, value: Double) {
    self.metric = metric
    self.value = value
  }

  public var body: some View {
    let reading = TodayMetricValue(metric: metric, value: value, style: .prominent)
      .fixedSize(horizontal: false, vertical: true)
    if let comparison = TodayReferenceComparison(metric: metric, value: value) {
      let normal = comparison.status == .normal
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
