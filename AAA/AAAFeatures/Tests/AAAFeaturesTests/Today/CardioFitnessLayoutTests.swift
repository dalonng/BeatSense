@testable import AAAFeatures
@testable import AACUseCases
import AANModels
import SwiftUI
import Testing

@MainActor
struct CardioFitnessLayoutTests {
  @Test(arguments: ["zh-Hans", "fr"])
  func `the Trends gap legend fits alongside the cardio fitness baseline`(language: String) throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    let end = try Date("2026-11-12T00:00:00Z", strategy: .iso8601)
    let interval = try #require(TrendsPeriod.sevenDays.interval(endingAt: end, calendar: calendar))
    let baseline = try #require(HealthBaselineRange(lowerBound: 39.2, median: 40.5, upperBound: 41.3))
    let readings = try [(7, 40.2), (6, 41.1), (4, 39.5), (1, 42.6)].map { offset, value in
      let day = try #require(calendar.date(byAdding: .day, value: -offset, to: end))
      return DailyHealthValue(day: day, value: value)
    }
    let content = HealthTrendCard.Content.measurement(
      .vo2Max, series: .readings(readings), baseline: .init(range: baseline, window: .ninetyDays)
    )
    for (width, size) in [(320.0, DynamicTypeSize.large), (560.0, .accessibility2)] {
      func render(connectsGaps: Bool) throws -> UIImage {
        let card = HealthTrendCard(content: content, interval: interval, calendar: calendar, connectsGaps: connectsGaps)
          .environment(\.locale, Locale(identifier: language))
          .environment(\.dynamicTypeSize, size)
        let renderer = ImageRenderer(content: card)
        renderer.proposedSize = ProposedViewSize(width: width, height: nil)
        return try #require(renderer.uiImage)
      }
      let image = try render(connectsGaps: true)
      let baselineOnlyLegend = try render(connectsGaps: false)
      #expect(image.size.width <= width)
      #expect(image.size.height > baselineOnlyLegend.size.height)
      try Attachment.record(#require(image.pngData()), named: "fitness-gaps-\(language)-\(Int(width)).png")
    }
  }

  @Test(arguments: ["zh-Hans", "zh-Hant", "en", "de", "fr", "es", "ja", "ko"])
  func `an older estimate with a comparison fits narrow and accessibility layouts`(language: String) throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    let end = try Date("2026-11-12T00:00:00Z", strategy: .iso8601)
    let interval = try #require(TrendsPeriod.ninetyDays.interval(endingAt: end, calendar: calendar))
    let date = try Date("2026-09-21T13:20:00Z", strategy: .iso8601)
    let baseline = try #require(HealthBaselineRange(lowerBound: 39.2, median: 40.5, upperBound: 41.3))
    let assessment = TodayBaselineAssessment(
      todayValue: 42.6, status: .compared(difference: 2.1, position: .aboveRange),
      window: .ninetyDays, baselineMedian: 40.5
    )
    let row = TodayHealthMetricRow(
      metric: .measurement(.vo2Max), measurement: .baselineSample(value: 42.6, date: date, assessment: assessment),
      today: calendar.dateInterval(of: .day, for: end - 1)
    )
    let chart = HealthTrendCard(
      content: .measurement(
        .vo2Max, series: .readings([.init(day: calendar.startOfDay(for: date), value: 42.6)]),
        baseline: .init(range: baseline, window: .ninetyDays)
      ),
      interval: interval, calendar: calendar, defaultSummary: .latest
    )
    for (width, size) in [(320.0, DynamicTypeSize.large), (560.0, .accessibility2)] {
      let content = VStack {
        row.padding()
        chart
      }
      .environment(\.locale, Locale(identifier: language))
      .environment(\.dynamicTypeSize, size)
      .environment(\.timeZone, .gmt)
      .background(Color.white)
      let renderer = ImageRenderer(content: content)
      renderer.proposedSize = ProposedViewSize(width: width, height: nil)
      let image = try #require(renderer.uiImage)
      #expect(image.size.width <= width)
      #expect(image.size.height > 0)
      try Attachment.record(#require(image.pngData()), named: "fitness-\(language)-\(Int(width)).png")
    }
  }
}
