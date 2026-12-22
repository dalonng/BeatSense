import AAGComponents
import AAODesignSystem
import SwiftUI

struct HealthInsightDetail: View {
  let article: HealthInsight.Article

  var body: some View {
    VStack(spacing: AppSpacing.xlarge) {
      VStack(spacing: AppSpacing.medium) {
        HealthInsightIcon(article: article, size: 88)
        Text(article.title)
          .font(.title2.bold())
          .accessibilityAddTraits(.isHeader)
        Text(article.summary)
          .foregroundStyle(AppColors.secondaryText)
      }
      .multilineTextAlignment(.center)

      VStack(alignment: .leading, spacing: AppSpacing.regular) {
        Text(article.explanation)
        Divider()
        section(.insightsTip, symbol: "lightbulb.fill", body: article.tip)
        section(.insightsCaution, symbol: "info.circle.fill", body: article.caution)
      }
      .lineSpacing(AppSpacing.tiny)
      .healthCardContent()

      VStack(alignment: .leading, spacing: AppSpacing.tiny) {
        Text(.insightsSources)
          .font(.headline)
          .accessibilityAddTraits(.isHeader)
        ForEach(article.sources, id: \.url) { source in
          Link(destination: source.url) {
            Label(source.title, systemImage: "arrow.up.right")
              .frame(minWidth: 0, maxWidth: .infinity, minHeight: 44, alignment: .leading)
          }
          .font(.subheadline)
          .tint(AppColors.link)
        }
      }
    }
    .fixedSize(horizontal: false, vertical: true)
  }

  private func section(_ title: LocalizedStringResource, symbol: String, body: LocalizedStringResource) -> some View {
    VStack(alignment: .leading, spacing: AppSpacing.small) {
      HStack(spacing: AppSpacing.small) {
        Image(systemName: symbol)
          .foregroundStyle(article.tint)
          .accessibilityHidden(true)
        Text(title)
          .accessibilityAddTraits(.isHeader)
      }
      .font(.headline)
      Text(body)
    }
  }
}
