@testable import AAGComponents
import AANModels
import SwiftUI
import Testing
import UIKit

@MainActor
struct SleepLayoutPreviewTests {
  @Test(arguments: ["zh-Hans", "zh-Hant", "de", "en", "es", "fr", "ja", "ko"])
  func `sleep duration and guidance fit phone and tablet content widths`(language: String) throws {
    let start = Date(timeIntervalSinceReferenceDate: 0)
    let seconds: TimeInterval = 7 * 3600 - 1
    let summary = SleepSummary(
      startDate: start, endDate: start.addingTimeInterval(seconds), stageDurations: [.core: seconds]
    )
    let adult = SleepDurationRecommendation(age: .years(26 ... 64), hours: 7 ... 9)
    let recommendations = try SleepDurationRecommendations(all: [adult], adult: adult, source: referenceSource())
    let position = adult.position(for: summary)
    for (width, textSize) in [(320.0, DynamicTypeSize.large), (560.0, .accessibility2)] {
      let screen = VStack(alignment: .leading, spacing: 16) {
        TodaySleepMetrics(summary: summary, position: position)
          .healthCardContent()
        TodaySleepAbout(
          recommendations: recommendations,
          recommendation: adult,
          usesAdultDefault: width < 400,
          position: position
        ) {
          EmptyView()
        }
      }
      .padding()
      .background(Color(uiColor: .systemGroupedBackground))
      .environment(\.dynamicTypeSize, textSize)
      .environment(\.locale, Locale(identifier: language))
      let proposal = CGSize(width: width, height: .greatestFiniteMagnitude)
      let size = UIHostingController(rootView: screen).sizeThatFits(in: proposal)
      #expect(size.width <= width)
      #expect(size.height > 0 && size.height.isFinite)
    }
  }
}
