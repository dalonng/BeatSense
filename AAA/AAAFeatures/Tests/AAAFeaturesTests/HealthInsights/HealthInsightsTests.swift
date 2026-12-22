@testable import AAAFeatures
import SwiftUI
import Testing

@MainActor
struct HealthInsightsTests {
  @Test(arguments: ["zh-Hans", "zh-Hant", "de", "en", "es", "fr", "ja", "ko"])
  func `each article has translated content and a direct source`(language: String) throws {
    // Read this language's table directly so a fallback to English cannot mask a missing translation.
    let directory = try #require(Bundle.module.url(forResource: language, withExtension: "lproj"))
    let bundle = try #require(Bundle(url: directory))
    var titles = Set<String>()
    for topic in HealthInsight.allCases {
      let article = topic.article
      #expect(!article.sources.isEmpty)
      #expect(article.sources.allSatisfy { $0.url.scheme == "https" && $0.url.host() != nil })
      #expect(UIImage(systemName: article.symbol) != nil)
      let text = [article.topic, article.title, article.summary, article.explanation, article.tip, article.caution]
      for resource in text + article.sources.map(\.title) {
        let value = bundle.localizedString(forKey: resource.key, value: nil, table: resource.table)
        #expect(!value.isEmpty && value != resource.key)
      }
      titles.insert(bundle.localizedString(forKey: article.title.key, value: nil, table: article.title.table))
    }
    #expect(titles.count == HealthInsight.allCases.count)
  }

  @Test(arguments: ["zh-Hans", "zh-Hant", "de", "en", "es", "fr", "ja", "ko"])
  func `list and article with multiple sources fit narrow and accessibility layouts`(language: String) throws {
    for (width, size, scheme) in [
      (320.0, DynamicTypeSize.large, ColorScheme.light),
      (393.0, .large, .dark),
      (560.0, .accessibility2, .light),
    ] {
      let name = "insights-\(language)-\(Int(width))"
      func check(_ view: some View, page: String) throws {
        let content = view
          .padding(16)
          .background(Color(uiColor: .systemGroupedBackground))
          .environment(\.locale, Locale(identifier: language))
          .environment(\.dynamicTypeSize, size)
          .environment(\.colorScheme, scheme)
        let renderer = ImageRenderer(content: content)
        renderer.proposedSize = ProposedViewSize(width: width, height: nil)
        let image = try #require(renderer.uiImage)
        #expect(image.size.width <= width && image.size.height > 0)
        if language == "zh-Hans" || language == "de" {
          try Attachment.record(#require(image.pngData()), named: "\(name)-\(page).png")
        }
      }
      try check(HealthInsightsContent(), page: "list")
      try check(HealthInsightDetail(article: HealthInsight.bloodOxygen.article), page: "oxygen")
    }
  }
}
