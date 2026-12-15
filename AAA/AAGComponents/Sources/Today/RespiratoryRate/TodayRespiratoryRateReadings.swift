import AANModels
import AAODesignSystem
import SwiftUI

public struct TodayRespiratoryRateReadings: View {
  @Environment(\.calendar) private var calendar
  @Environment(\.timeZone) private var timeZone
  @ScaledMetric(relativeTo: .headline) private var iconHeight = 26.0

  private let title: LocalizedStringResource
  private let systemImage: String
  private let day: DateInterval
  private let points: [IntradayHealthPoint]
  private let emptyLabel: LocalizedStringResource

  public init(
    title: LocalizedStringResource,
    systemImage: String,
    day: DateInterval,
    points: [IntradayHealthPoint],
    emptyLabel: LocalizedStringResource
  ) {
    self.title = title
    self.systemImage = systemImage
    self.day = day
    self.points = points
    self.emptyLabel = emptyLabel
  }

  public var body: some View {
    let timeline = RespiratoryRateTimeline(day: day, points: points, calendar: localCalendar)
    VStack(alignment: .leading, spacing: AppSpacing.small) {
      if let latest = timeline.points.last {
        card(title) {
          TodayMetricValue(metric: .respiratoryRate, value: latest.reading.value, style: .prominent)
            .fixedSize(horizontal: false, vertical: true)
          Text(latest.referenceLabel)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(AppColors.tint)
            .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
      }

      card(.todayRespiratoryRateTimeline) {
        TodayRespiratoryRateChart(timeline: timeline, emptyLabel: emptyLabel)
      }
    }
    .fontDesign(.rounded)
  }

  private var localCalendar: Calendar {
    var local = calendar
    local.timeZone = timeZone
    return local
  }

  private func card(_ heading: LocalizedStringResource, @ViewBuilder content: () -> some View) -> some View {
    VStack(alignment: .leading, spacing: AppSpacing.small) {
      HStack(spacing: AppSpacing.small) {
        Image(systemName: systemImage)
          .foregroundStyle(.tint)
          .frame(width: iconHeight * 1.25, height: iconHeight)
          .background(.tint.opacity(0.16), in: .rect(cornerRadius: iconHeight / 3))
          .accessibilityHidden(true)
        Text(heading)
          .fixedSize(horizontal: false, vertical: true)
          .accessibilityAddTraits(.isHeader)
      }
      .font(.headline)
      content()
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(AppPadding.regular)
    .background(AppColors.groupedSurface, in: .rect(cornerRadius: 16))
  }
}

public struct TodayRespiratoryRateAbout: View {
  @ScaledMetric(relativeTo: .title3) private var iconSize = 44.0
  private let title: LocalizedStringResource

  public init(title: LocalizedStringResource) {
    self.title = title
  }

  public var body: some View {
    VStack(alignment: .leading, spacing: AppSpacing.medium) {
      HStack(spacing: AppSpacing.small) {
        Image(systemName: "doc.text")
          .font(.title2)
          .foregroundStyle(.white)
          .frame(width: iconSize, height: iconSize)
          .background(.tint, in: .rect(cornerRadius: iconSize / 3))
          .accessibilityHidden(true)
        Text(title)
          .font(.title3.weight(.medium))
          .fixedSize(horizontal: false, vertical: true)
          .accessibilityAddTraits(.isHeader)
      }

      VStack(alignment: .leading, spacing: AppSpacing.small) {
        Text(.todayRespiratoryRateAboutBody)
          .fixedSize(horizontal: false, vertical: true)
        if let source = URL(string: "https://medlineplus.gov/ency/article/007198.htm") {
          Link(destination: source) {
            Label(.todayRespiratoryRateAboutSource, systemImage: "arrow.up.right")
              .frame(minHeight: 44)
          }
          .font(.subheadline)
          .tint(AppColors.link)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(AppPadding.regular)
      .background(AppColors.groupedSurface, in: .rect(cornerRadius: 16))
    }
    .padding(.top, AppPadding.small)
  }
}
