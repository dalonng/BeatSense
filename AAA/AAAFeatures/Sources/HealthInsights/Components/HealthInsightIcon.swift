import SwiftUI

struct HealthInsightIcon: View {
  let article: HealthInsight.Article
  let size: CGFloat

  var body: some View {
    ZStack {
      Circle().fill(article.tint.opacity(0.12))
      Circle().fill(article.tint.opacity(0.22)).padding(size * 0.08)
      Circle().fill(article.tint.gradient).padding(size * 0.16)
      Image(systemName: article.symbol)
        .resizable()
        .scaledToFit()
        .foregroundStyle(.white)
        .padding(size * 0.31)
    }
    .frame(width: size, height: size)
    .accessibilityHidden(true)
  }
}
