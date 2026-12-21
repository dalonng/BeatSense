import AAODesignSystem
import SwiftUI

struct HealthAboutCard<Content: View>: View {
  @ScaledMetric(relativeTo: .title3) private var iconSize = 44.0

  let title: LocalizedStringResource
  let source: URL?
  let sourceTitle: LocalizedStringResource
  @ViewBuilder let content: Content

  var body: some View {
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
        content
        if let source {
          Link(destination: source) {
            Label(sourceTitle, systemImage: "arrow.up.right")
              .frame(minWidth: 0, maxWidth: .infinity, minHeight: 44, alignment: .leading)
          }
          .font(.subheadline)
          .tint(AppColors.link)
        }
      }
      .healthCardContent()
    }
    .padding(.top, AppPadding.small)
  }
}
