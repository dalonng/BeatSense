import AAGComponents
import AAODesignSystem
import SwiftUI

struct HealthInsightsScreen: View {
  var body: some View {
    NavigationStack {
      ScrollView {
        HealthInsightsContent()
          .healthPageContent(alignment: .leading)
      }
      .background(AppColors.groupedBackground)
      .navigationTitle(Text(.tabHealthInsights))
      .navigationDestination(for: HealthInsight.self) { insight in
        let article = insight.article
        ScrollView {
          HealthInsightDetail(article: article)
            .healthPageContent(alignment: .leading)
        }
        .background(AppColors.groupedBackground)
        .navigationTitle(Text(article.topic))
        .navigationBarTitleDisplayMode(.inline)
      }
    }
  }
}
