import AANModels
import AAODesignSystem
import SwiftUI

public struct TodaySleepMetrics: View {
  private let summary: SleepSummary
  private let isShort: Bool

  public init(summary: SleepSummary, position: SleepDurationRecommendation.Position?) {
    self.summary = summary
    isShort = position == .below
  }

  public var body: some View {
    ViewThatFits(in: .horizontal) {
      HStack(spacing: AppSpacing.small) {
        badges
      }
      .fixedSize(horizontal: true, vertical: false)
      VStack(alignment: .leading, spacing: AppSpacing.small) {
        badges
      }
    }
    .font(.subheadline.monospacedDigit())
  }

  @ViewBuilder private var badges: some View {
    let tint = isShort ? AppColors.warning : Color.teal
    Label {
      summary.durationText(width: .abbreviated)
    } icon: {
      Image(systemName: isShort ? "exclamationmark.circle.fill" : "timer")
        .foregroundStyle(tint)
    }
    .padding(.horizontal, AppPadding.small)
    .padding(.vertical, AppPadding.tiny)
    .background(tint.opacity(0.15), in: Capsule())
    .accessibilityLabel(Text(isShort ? .todaySleepRecommendationBelow : .todaySleepDuration))
    .accessibilityValue(summary.durationText(width: .wide))

    Label {
      SleepTimeRange(summary: summary)
    } icon: {
      Image(systemName: "moon.zzz.fill")
        .foregroundStyle(.indigo)
    }
    .padding(.horizontal, AppPadding.small)
    .padding(.vertical, AppPadding.tiny)
    .background(.indigo.opacity(0.15), in: Capsule())
    .accessibilityLabel(Text(.todaySleepPeriod))
    .accessibilityValue(summary.spokenPeriod)
  }
}

struct SleepTimeRange: View {
  @Environment(\.locale) private var locale
  @Environment(\.timeZone) private var timeZone

  let summary: SleepSummary

  var body: some View {
    let clock = Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, timeZone: timeZone)
    let start = summary.startDate.formatted(clock)
    let end = summary.endDate.formatted(clock)
    Text(.todaySleepTimeRange(start, end))
      .accessibilityLabel(summary.spokenPeriod)
  }
}

extension SleepSummary {
  /// Rounding 6 h 59 min up to 7 h would contradict the short-sleep indicator.
  func durationText(width: Duration.UnitsFormatStyle.UnitWidth) -> Text {
    guard asleepDuration >= 60 else {
      return Text(.todaySleepStageUnderMinute)
    }
    return Text(
      Duration.seconds(asleepDuration),
      format: .units(allowed: [.hours, .minutes], width: width, fractionalPart: .hide(rounded: .down))
    )
  }

  fileprivate var spokenPeriod: Text {
    Text(startDate ..< endDate, format: .interval.month(.abbreviated).day().hour().minute())
  }
}
