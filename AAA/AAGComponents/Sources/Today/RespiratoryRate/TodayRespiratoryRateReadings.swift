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
  private let average: Double?
  private let points: [IntradayHealthPoint]
  private let emptyLabel: LocalizedStringResource

  public init(
    title: LocalizedStringResource,
    systemImage: String,
    day: DateInterval,
    average: Double?,
    points: [IntradayHealthPoint],
    emptyLabel: LocalizedStringResource
  ) {
    self.title = title
    self.systemImage = systemImage
    self.day = day
    self.average = average
    self.points = points
    self.emptyLabel = emptyLabel
  }

  public var body: some View {
    let timeline = RespiratoryRateTimeline(day: day, points: points, calendar: localCalendar)
    VStack(alignment: .leading, spacing: AppSpacing.small) {
      if let average {
        card {
          heading(title)
          TodayReferenceReading(metric: .respiratoryRate, value: average)
        }
        .accessibilityElement(children: .combine)
      }

      card {
        TodayRespiratoryRateChart(
          timeline: timeline,
          emptyLabel: emptyLabel,
          heading: heading(.todayRespiratoryRateTimeline)
        )
      }
    }
    .fontDesign(.rounded)
  }

  private var localCalendar: Calendar {
    var local = calendar
    local.timeZone = timeZone
    return local
  }

  private func heading(_ title: LocalizedStringResource) -> some View {
    HStack(spacing: AppSpacing.small) {
      Image(systemName: systemImage)
        .foregroundStyle(.tint)
        .frame(width: iconHeight * 1.25, height: iconHeight)
        .background(.tint.opacity(0.16), in: .rect(cornerRadius: iconHeight / 3))
        .accessibilityHidden(true)
      Text(title)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityAddTraits(.isHeader)
    }
    .font(.headline)
  }

  private func card(@ViewBuilder content: () -> some View) -> some View {
    VStack(alignment: .leading, spacing: AppSpacing.small, content: content)
      .healthCardContent()
  }
}
