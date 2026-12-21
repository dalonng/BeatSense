import AANModels
import AAODesignSystem
import SwiftUI

public struct TodayBaselineStatusView: View {
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.locale) private var locale

  private let metric: HealthCardMetric
  private let assessment: TodayBaselineAssessment

  public init(metric: HealthCardMetric, assessment: TodayBaselineAssessment) {
    self.metric = metric
    self.assessment = assessment
  }

  public var body: some View {
    switch assessment.status {
    case .building:
      if let value = assessment.todayValue {
        TodayMetricValue(metric: metric.valueMetric, value: value, style: .prominent)
      } else if metric == .sleepHeartRate {
        noCurrentReading
      }
    case .noCurrentReading:
      noCurrentReading
    case let .compared(difference, position):
      if let value = assessment.todayValue {
        comparison(value: value, difference: difference, position: position)
      }
    }
    if let label = assessment.window?.shortBaselineLabel {
      Text(label)
        .font(.caption)
        .foregroundStyle(AppColors.secondaryText)
        .fixedSize(horizontal: false, vertical: true)
    }
  }

  private var noCurrentReading: some View {
    let label: LocalizedStringResource = switch metric {
    case .sleepHeartRate: .todayBaselineNoSleepHeartRate
    case .measurement(.heartRateVariability): .todayBaselineNoComparableReading
    case .measurement: .todayBaselineNoCurrentReading
    }
    return Text(label)
      .font(.footnote.weight(.medium))
      .foregroundStyle(AppColors.secondaryText)
      .fixedSize(horizontal: false, vertical: true)
  }

  private func comparison(value: Double, difference: Double, position: TodayBaselineAssessment.Position) -> some View {
    let reading = comparisonReading(value, difference: Difference(difference, locale: locale))
    let status = HStack(alignment: .lastTextBaseline, spacing: AppSpacing.tiny) {
      Text(position.localizedLabel)
        .foregroundStyle(AppColors.primaryText)
        .multilineTextAlignment(.trailing)
        .fixedSize(horizontal: false, vertical: true)
      if let indicator = position.indicator(for: metric, colorScheme: colorScheme) {
        Image(systemName: indicator.systemImage)
          .foregroundStyle(indicator.color)
          .imageScale(.large)
          .accessibilityHidden(true)
      }
    }
    .font(.footnote.weight(.medium))
    return ViewThatFits(in: .horizontal) {
      HStack(spacing: 0) {
        reading
        Spacer(minLength: AppSpacing.small)
        status
      }
      VStack(alignment: .leading, spacing: AppSpacing.tiny) {
        reading
        status.frame(maxWidth: .infinity, alignment: .trailing)
      }
    }
  }

  private func comparisonReading(_ reading: Double, difference: Difference) -> some View {
    let delta = Text(verbatim: difference.number)
      .font(.footnote.weight(.semibold).monospacedDigit())
      .foregroundStyle(difference.color(for: metric, colorScheme: colorScheme))
      .accessibilityLabel(Text(
        metric == .measurement(.heartRateVariability) ? .todayBaselineHeartRateVariabilityDifference(difference.number)
          : .todayBaselineHeartRateDifference(difference.number)
      ))
    return ViewThatFits(in: .horizontal) {
      if let parts = TodayMetricValue.numberAndUnit(metric: metric.valueMetric, value: reading, locale: locale) {
        HStack(alignment: .lastTextBaseline, spacing: AppSpacing.tiny) {
          Text(verbatim: parts.number)
            .font(.title.weight(.semibold).monospacedDigit())
            .accessibilityLabel(TodayMetricValue.label(
              metric: metric.valueMetric, value: reading, locale: locale, spoken: true
            ))
          VStack(spacing: 0) {
            delta
            Text(verbatim: parts.unit)
              .font(.subheadline)
              .accessibilityHidden(true)
          }
        }
      }
      VStack(alignment: .leading, spacing: AppSpacing.tiny) {
        TodayMetricValue(metric: metric.valueMetric, value: reading, style: .prominent)
        delta
      }
    }
  }

  struct Difference {
    let number: String
    private let value: Double

    init(_ difference: Double, locale: Locale) {
      // The sign follows the displayed difference from P50, independently of the P10–P90 status.
      value = abs(difference) <= 0.05 ? 0 : difference
      number = value.formatted(
        .number.precision(.fractionLength(0 ... 1)).sign(strategy: .always(includingZero: false)).locale(locale)
      )
    }

    func color(for metric: HealthCardMetric, colorScheme: ColorScheme) -> Color {
      guard value != 0 else {
        return AppColors.secondaryText
      }
      let favorable: Bool
      switch metric {
      case .measurement(.restingHeartRate), .sleepHeartRate: favorable = value < 0
      case .measurement(.heartRateVariability): favorable = value > 0
      case .measurement: return AppColors.secondaryText
      }
      return favorable ? colorScheme.baselineGreen : AppColors.warning.mix(with: AppColors.primaryText, by: 0.4)
    }
  }
}
