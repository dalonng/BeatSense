@testable import AAAFeatures
import AANModels
import SwiftUI
import Testing

@MainActor
struct SleepTrendLayoutTests {
  @Test func `sleep heart rate shows a weekly average in Trends and a dated reading in Today`() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    let end = try Date("2026-03-21T00:00:00Z", strategy: .iso8601)
    let interval = try #require(TrendsPeriod.sevenDays.interval(endingAt: end, calendar: calendar))
    let readings = try [(8, 72.0), (7, 56), (6, 51), (4, 52), (3, 58), (2, 54), (1, 59)].map { offset, bpm in
      let day = try #require(calendar.date(byAdding: .day, value: -offset, to: end))
      return DailyHealthValue(day: day, value: bpm)
    }
    let content = HealthTrendCard.Content.sleepHeartRate(.ready(
      assessment: .init(todayValue: 59, status: .building, window: nil), readings: readings, baseline: nil
    ))
    let trend = HealthTrendCard(content: content, interval: interval, calendar: calendar)
    let detail = HealthTrendCard(content: content, interval: interval, calendar: calendar, defaultSummary: .latest)
    #expect(trend.defaultSummary == .periodAverage)
    for (name, card) in [("trends", trend), ("today", detail)] {
      let renderer = ImageRenderer(content: card.environment(\.locale, Locale(identifier: "zh-Hans")))
      renderer.proposedSize = ProposedViewSize(width: 350, height: nil)
      let image = try #require(renderer.uiImage)
      #expect(image.size.width <= 350)
      try Attachment.record(#require(image.pngData()), named: "sleep-heart-rate-\(name).png")
    }
  }

  @Test(arguments: ["zh-Hans", "zh-Hant", "de", "en", "es", "fr", "ja", "ko"])
  func `sleep charts fit narrow and large text layouts across both ranges`(language: String) throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    let end = try Date("2026-03-21T00:00:00Z", strategy: .iso8601)
    let nights = [
      (29, 420), (28, 390), (27, 474), (26, 405), (25, 431), (24, 470), (23, 381), (22, 465),
      (19, 415), (18, 422), (17, 395), (16, 434), (15, 448), (14, 390), (13, 405), (12, 459),
      (11, 421), (10, 387), (9, 454), (8, 431), (1, 435),
    ]
    let readings = try nights.map { daysAgo, minutes in
      let day = try #require(calendar.date(byAdding: .day, value: -daysAgo, to: end))
      return DailyHealthValue(day: day, value: Double(minutes * 60))
    }
    // The weekly chart has just one point. The monthly chart includes several gaps.
    for (period, width, size) in [
      (TrendsPeriod.thirtyDays, 320.0, DynamicTypeSize.large),
      (.sevenDays, 560.0, .accessibility2),
    ] {
      let interval = try #require(period.interval(endingAt: end, calendar: calendar))
      let card = HealthTrendCard(
        content: .sleepDuration(.readings(readings)), interval: interval, calendar: calendar, connectsGaps: true
      )
      .environment(\.locale, Locale(identifier: language))
      .environment(\.dynamicTypeSize, size)
      let renderer = ImageRenderer(content: card)
      renderer.proposedSize = ProposedViewSize(width: width, height: nil)
      let image = try #require(renderer.uiImage)
      #expect(image.size.width <= width)
      #expect(image.size.height > 0)
      try Attachment.record(#require(image.pngData()), named: "sleep-\(language)-\(period.rawValue).png")
    }
  }
}
