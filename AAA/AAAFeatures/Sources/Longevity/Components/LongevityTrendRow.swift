import AACUseCases
import AAGComponents
import AANModels
import AAODesignSystem
import SwiftUI

struct LongevityTrendRow: View {
  enum Metric: Equatable {
    case sleep(recommendedHours: ClosedRange<Int>?)
    case regularity, points, restingHeartRate, fitness

    var title: LocalizedStringResource {
      switch self {
      case .sleep: .todayHealthSleep
      case .regularity: .longevityRegularity
      case .points: .longevityHeartPoints
      case .restingHeartRate: TodayHealthMetric.restingHeartRate.localizedTitle
      case .fitness: TodayHealthMetric.vo2Max.localizedTitle
      }
    }

    var symbol: String {
      switch self {
      case .sleep: "bed.double.fill"
      case .regularity: "clock.fill"
      case .points: "bolt.heart.fill"
      case .restingHeartRate: TodayHealthMetric.restingHeartRate.titleSystemImage
      case .fitness: TodayHealthMetric.vo2Max.titleSystemImage
      }
    }

    var tint: Color {
      switch self {
      case .sleep: .teal
      case .regularity: .indigo
      case .points: .pink
      case .restingHeartRate: TodayHealthMetric.restingHeartRate.tintColor
      case .fitness: TodayHealthMetric.vo2Max.tintColor
      }
    }

    func displayedValue(_ value: Double) -> Double {
      switch self {
      case .sleep, .regularity: (value / 60).rounded(.down) * 60
      case .points, .restingHeartRate, .fitness: (value * 10).rounded(.toNearestOrEven) / 10
      }
    }

    func change(in trend: ReadLongevity.Trend?) -> LongevityComparison? {
      guard case let .comparison(_, recent, previous) = trend else {
        return nil
      }
      let current = displayedValue(recent.value)
      let prior = displayedValue(previous.value)
      guard current != prior else {
        return .equal
      }

      let improvement: Double
      switch self {
      case .points, .fitness: improvement = current - prior
      case .regularity, .restingHeartRate: improvement = prior - current
      case let .sleep(hours?):
        func distance(_ seconds: Double) -> Double {
          max(0, Double(hours.lowerBound * 3600) - seconds, seconds - Double(hours.upperBound * 3600))
        }
        improvement = distance(prior) - distance(current)
      case .sleep(nil): improvement = 0
      }
      let assessment: LongevityComparison.Assessment = if improvement == 0 {
        .neutral
      } else {
        improvement > 0 ? .favorable : .unfavorable
      }
      return current > prior ? .higher(assessment) : .lower(assessment)
    }
  }

  @Environment(\.locale) private var locale
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor

  let metric: Metric
  let trend: ReadLongevity.Trend?
  let isCheckingCache: Bool

  var body: some View {
    VStack(alignment: .leading, spacing: AppSpacing.small) {
      HStack {
        Image(systemName: metric.symbol)
          .foregroundStyle(metric.tint)
          .accessibilityHidden(true)
        Text(metric.title)
          .font(.headline)
          .fixedSize(horizontal: false, vertical: true)
        Spacer(minLength: 0)
        direction
      }
      switch trend {
      case let .comparison(period, recent, previous):
        readings(period, recent: recent, previous: previous)
      case .summary(nil, nil):
        secondary(metric == .regularity ? .longevityInsufficient : .longevityEmpty)
      case let .summary(recent, previous):
        if let recent, let previous {
          readings(.threeMonths, recent: recent, previous: previous)
        } else if let recent {
          reading(.longevityRecent, recent)
        } else if let previous {
          reading(.longevityPrevious, previous)
        }
        Text(.longevityInsufficientComparison)
          .font(.footnote)
          .foregroundStyle(AppColors.secondaryText)
          .fixedSize(horizontal: false, vertical: true)
      case .failed: secondary(.longevityFailed)
      case .needsAuthorization: secondary(.longevityEffortPrompt)
      case nil:
        LongevityLoading(isCheckingCache: isCheckingCache)
          .font(.subheadline)
          .foregroundStyle(AppColors.secondaryText)
      }
    }
    .accessibilityElement(children: .combine)
  }

  @ViewBuilder private var direction: some View {
    if let indicator = metric.change(in: trend) {
      let assessment = indicator.assessment
      if differentiateWithoutColor, let label = assessment.label {
        Text(label)
          .font(.footnote.weight(.medium))
          .multilineTextAlignment(.trailing)
          .fixedSize(horizontal: false, vertical: true)
          .accessibilityHidden(true)
      }
      Image(systemName: indicator.symbol)
        .font(.title3)
        .foregroundStyle(assessment.symbolColor(in: colorScheme))
        .accessibilityLabel(Text(indicator.trendLabel))
        .accessibilityValue(assessment.label.map { Text($0) } ?? Text(verbatim: ""))
    }
  }

  private func secondary(_ title: LocalizedStringResource) -> some View {
    Text(title)
      .font(.subheadline)
      .foregroundStyle(AppColors.secondaryText)
      .fixedSize(horizontal: false, vertical: true)
  }

  private func readings(
    _ period: ReadLongevity.Period, recent: ReadLongevity.Average, previous: ReadLongevity.Average
  ) -> some View {
    let days = period.dayCount?.formatted(.number.locale(locale))
    let recentTitle: LocalizedStringResource = days.map { .longevityRecentDays($0) } ?? .longevityRecent
    let previousTitle: LocalizedStringResource = days.map { .longevityPreviousDays($0) } ?? .longevityPrevious
    return ViewThatFits(in: .horizontal) {
      HStack(alignment: .top, spacing: AppSpacing.regular) {
        reading(recentTitle, recent)
          .fixedSize(horizontal: true, vertical: false)
        Spacer(minLength: 0)
        reading(previousTitle, previous, alignment: .trailing)
          .fixedSize(horizontal: true, vertical: false)
      }
      VStack(alignment: .leading, spacing: AppSpacing.small) {
        reading(recentTitle, recent)
        reading(previousTitle, previous)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private func reading(
    _ title: LocalizedStringResource, _ average: ReadLongevity.Average, alignment: HorizontalAlignment = .leading
  ) -> some View {
    VStack(alignment: alignment, spacing: AppSpacing.micro) {
      Text(title)
        .font(.caption)
        .foregroundStyle(AppColors.secondaryText)
      let displayed = metric.displayedValue(average.value)
      value(displayed)
        .font(.subheadline.weight(.semibold).monospacedDigit())
        .accessibilityLabel(value(displayed, spoken: true))
      Text(.longevityDays(average.days.formatted(.number.locale(locale))))
        .font(.caption2)
        .foregroundStyle(AppColors.secondaryText)
    }
  }

  private func value(_ number: Double, spoken: Bool = false) -> Text {
    switch metric {
    case .sleep:
      .sleepDuration(number, width: spoken ? .wide : .abbreviated)
    case .regularity:
      Text(Duration.seconds(number), format: .units(
        allowed: [.minutes], width: spoken ? .wide : .abbreviated, fractionalPart: .hide(rounded: .down)
      ))
    case .points:
      Text(.longevityPoints(number.formatted(.number.precision(.fractionLength(0 ... 1)).locale(locale))))
    case .restingHeartRate, .fitness:
      TodayMetricValue.label(
        metric: metric == .fitness ? .vo2Max : .restingHeartRate, value: number, locale: locale, spoken: spoken
      )
    }
  }
}
