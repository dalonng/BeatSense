import AAODesignSystem
import SwiftUI

public struct TodayMetricRow<Detail: View, Content: View>: View {
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  private let title: LocalizedStringResource
  private let systemImage: String
  private let detail: Detail
  private let content: Content

  public init(
    title: LocalizedStringResource,
    systemImage: String,
    detail: Detail,
    @ViewBuilder content: () -> Content
  ) {
    self.title = title
    self.systemImage = systemImage
    self.detail = detail
    self.content = content()
  }

  public var body: some View {
    VStack(alignment: .leading, spacing: AppSpacing.tiny) {
      header
      content
    }
    .accessibilityElement(children: .combine)
  }

  private var header: some View {
    let heading = Label {
      Text(title)
        .fixedSize(horizontal: false, vertical: true)
    } icon: {
      Image(systemName: systemImage)
        .accessibilityHidden(true)
    }
    .font(.headline)
    .foregroundStyle(.tint)
    let details = detail
      .font(.subheadline)
      .foregroundStyle(AppColors.secondaryText)
    return VStack(alignment: .leading, spacing: AppSpacing.tiny) {
      HStack(alignment: .firstTextBaseline, spacing: AppSpacing.small) {
        if dynamicTypeSize.isAccessibilitySize {
          heading
          Spacer(minLength: 0)
        } else {
          ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: AppSpacing.small) {
              heading
              Spacer(minLength: 0)
              details
            }
            HStack(alignment: .firstTextBaseline, spacing: AppSpacing.small) {
              heading
              Spacer(minLength: 0)
              VStack(alignment: .trailing, spacing: AppSpacing.micro) {
                details
              }
              .multilineTextAlignment(.trailing)
            }
          }
        }
        Image(systemName: "chevron.forward")
          .font(.caption.weight(.semibold))
          .foregroundStyle(AppColors.secondaryText)
          .accessibilityHidden(true)
      }
      if dynamicTypeSize.isAccessibilitySize {
        details
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement(children: .combine)
  }
}

public struct TodayMetricTimestamp: View {
  private let date: Date
  private let today: DateInterval?

  public init(_ date: Date, today: DateInterval?) {
    self.date = date
    self.today = today
  }

  public var body: some View {
    Text(date, format: timestampFormat)
  }

  private var timestampFormat: Date.FormatStyle {
    let time = Date.FormatStyle.dateTime.hour().minute()
    if let today, date >= today.start, date < today.end {
      return time
    }
    return time.month(.abbreviated).day()
  }
}
