import AAGComponents
import AAODesignSystem
import SwiftUI

struct HealthInsightsContent: View {
  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    VStack(alignment: .leading, spacing: AppSpacing.xlarge) {
      section(.insightsReadings, topics: [.heartRate, .heartRateVariability, .bloodOxygen])
      section(.insightsSleepAndActivity, topics: [.sleep, .recovery, .activity])
    }
  }

  private func section(_ title: LocalizedStringResource, topics: [HealthInsight]) -> some View {
    VStack(alignment: .leading, spacing: AppSpacing.medium) {
      Text(title)
        .font(.title3.weight(.semibold))
        .accessibilityAddTraits(.isHeader)

      VStack(spacing: 0) {
        ForEach(topics, id: \.self) { topic in
          if topic != topics.first {
            Divider()
              .padding(.horizontal, AppPadding.regular)
          }
          NavigationLink(value: topic) {
            row(topic.article)
          }
          .buttonStyle(.plain)
        }
      }
      .healthCardSurface()
    }
  }

  private func row(_ article: HealthInsight.Article) -> some View {
    HStack(spacing: AppSpacing.medium) {
      if !typeSize.isAccessibilitySize {
        HealthInsightIcon(article: article, size: 52)
      }
      VStack(alignment: .leading, spacing: AppSpacing.tiny) {
        Text(article.title)
          .font(.headline)
        Text(article.summary)
          .font(.subheadline)
          .foregroundStyle(AppColors.secondaryText)
      }
      .fixedSize(horizontal: false, vertical: true)
      .frame(maxWidth: .infinity, alignment: .leading)
      Image(systemName: "chevron.forward")
        .font(.caption.weight(.semibold))
        .foregroundStyle(AppColors.secondaryText)
        .accessibilityHidden(true)
    }
    .padding(AppPadding.regular)
    .contentShape(.rect)
    .accessibilityElement(children: .combine)
  }
}
