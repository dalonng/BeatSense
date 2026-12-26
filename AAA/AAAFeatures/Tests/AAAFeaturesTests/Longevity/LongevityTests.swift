@testable import AAAFeatures
@testable import AACUseCases
import AANModels
import SwiftUI
import Testing

@MainActor
struct LongevityTests {
  private typealias Metric = LongevityTrendRow.Metric

  @Test func `only exact fitness ages have a status relative to actual age`() {
    #expect(LongevityComparison.fitnessAge(.years(38), actual: 39) == .lower(.favorable))
    #expect(LongevityComparison.fitnessAge(.years(42), actual: 40) == .higher(.unfavorable))
    #expect(LongevityComparison.fitnessAge(.years(59), actual: 59) == .equal)
    #expect(LongevityComparison.fitnessAge(.atMost(24), actual: 22) == nil)
    #expect(LongevityComparison.fitnessAge(.atLeast(85), actual: 89) == nil)
  }

  @Test func `the same arrow can have opposite meanings for different metrics`() {
    let increase = trend(61, 60)
    let decrease = trend(60, 61)
    for metric in [Metric.points, .fitness] {
      #expect(metric.change(in: increase) == .higher(.favorable))
      #expect(metric.change(in: decrease) == .lower(.unfavorable))
    }
    #expect(Metric.restingHeartRate.change(in: increase) == .higher(.unfavorable))
    #expect(Metric.restingHeartRate.change(in: decrease) == .lower(.favorable))
    #expect(Metric.regularity.change(in: trend(68 * 60, 66 * 60)) == .higher(.unfavorable))
    #expect(Metric.regularity.change(in: trend(66 * 60, 68 * 60)) == .lower(.favorable))
  }

  @Test func `sleep compares the distance to the recommended range in whole minutes`() {
    let adult = Metric.sleep(recommendedHours: 7 ... 9)
    let older = Metric.sleep(recommendedHours: 7 ... 8)
    #expect(adult.change(in: trend(388 * 60, 381 * 60)) == .higher(.favorable))
    #expect(adult.change(in: trend(6 * 3600, 7 * 3600)) == .lower(.unfavorable))
    #expect(adult.change(in: trend(9 * 3600, 10 * 3600)) == .lower(.favorable))
    #expect(adult.change(in: trend(9 * 3600 + 59, 7 * 3600)) == .higher(.neutral))
    #expect(adult.change(in: trend(10 * 3600, 6 * 3600)) == .higher(.neutral))
    #expect(older.change(in: trend(9 * 3600, 8 * 3600)) == .higher(.unfavorable))
    #expect(Metric.sleep(recommendedHours: nil).change(in: trend(8 * 3600, 6 * 3600)) == .higher(.neutral))
  }

  @Test func `only qualified periods show a trend and comparisons respect displayed precision`() {
    let metric = Metric.points
    #expect(metric.change(in: nil) == nil)
    #expect(metric.change(in: .failed) == nil)
    #expect(metric.change(in: .needsAuthorization) == nil)
    let recent = ReadLongevity.Average(value: 1, days: 15)
    let previous = ReadLongevity.Average(value: 0, days: 6)
    #expect(metric.change(in: .summary(recent: recent, previous: nil)) == nil)
    #expect(metric.change(in: .summary(recent: nil, previous: previous)) == nil)
    #expect(metric.change(in: .summary(recent: recent, previous: previous)) == nil)
    let fitness = trend(41, 39, period: .sevenDays, days: 2, previousDays: 2)
    #expect(Metric.fitness.change(in: fitness) == .higher(.favorable))
    #expect(metric.change(in: trend(3.25, 3.21)) == .equal)
    #expect(Metric.regularity.change(in: trend(1259, 1200)) == .equal)
  }

  @Test func `only the changed sections reload and stale results do not replace a new generation`() throws {
    let model = LongevityViewModel(clock: AppClock())
    try populate(model)
    #expect(model.pending.isEmpty)
    model.invalidate([.measurement(.heartRate), .measurement(.bloodOxygen)])
    #expect(model.pending.isEmpty)
    model.invalidate([.measurement(.vo2Max), .sleep])
    #expect(Set(model.pending.keys) == [.fitness, .sleep])
    let stale = try #require(model.pending[.fitness])
    model.invalidate([.measurement(.vo2Max)])
    model.apply(.fitness(.failed, age: .failed, source: nil), id: stale)
    #expect(model.age == .estimate(.years(37), actual: 39))
    try model.apply(.fitness(.failed, age: .failed, source: nil), id: #require(model.pending[.fitness]))
    #expect(model.age == .failed)
    #expect(model.fitness == .failed)
    #expect(model.sleep != nil)
    let oldSleepID = try #require(model.pending[.sleep])
    model.reset()
    model.apply(.sleep(.failed, regularity: .failed), id: oldSleepID)
    #expect(model.age == nil && model.sleep == nil && model.regularity == nil && model.fitness == nil)
    #expect(model.heartPoints == nil && model.restingHeartRate == nil)
    #expect(model.pending.count == 4)
  }

  @Test func `each section shows a preview without completing the refresh or replacing a newer reading`() throws {
    let model = LongevityViewModel(clock: AppClock())
    let pending = model.pending
    let previews: [ReadLongevity.Section: ReadLongevity.Update] = [
      .heartPoints: .heartPoints(trend(10, 14)),
      .sleep: .sleep(trend(21600, 21800), regularity: trend(100, 200)),
      .fitness: .fitness(trend(39, 41), age: .estimate(.years(36), actual: 39), source: FitnessAge.source),
      .restingHeartRate: .restingHeartRate(trend(60, 62)),
    ]
    for (section, preview) in previews {
      try model.applyPreview(preview, for: section, id: #require(pending[section]))
    }
    #expect(model.checkingCache.isEmpty && model.pending == pending)
    #expect(model.heartPoints == trend(10, 14))
    #expect(model.sleep == trend(21600, 21800) && model.regularity == trend(100, 200))
    #expect(model.fitness == trend(39, 41) && model.age == .estimate(.years(36), actual: 39))
    #expect(model.source == FitnessAge.source)
    #expect(model.restingHeartRate == trend(60, 62))

    try populate(model)
    #expect(model.pending.isEmpty)
    model.invalidate([.sleep, .measurement(.vo2Max), .measurement(.restingHeartRate)])
    model.retry(.heartPoints)
    for (section, preview) in previews {
      try model.applyPreview(preview, for: section, id: #require(model.pending[section]))
    }
    #expect(model.heartPoints == trend(3.4, 9.2))
    #expect(model.sleep == trend(388 * 60, 381 * 60) && model.regularity == trend(68 * 60, 66 * 60))
    #expect(model.fitness == trend(38.7, 38.7) && model.age == .estimate(.years(37), actual: 39))
    #expect(model.restingHeartRate == trend(59, 63))
  }

  @Test(arguments: ReadLongevity.Section.allCases)
  func `only a current cache miss shows the corresponding loader`(section: ReadLongevity.Section) async throws {
    let model = LongevityViewModel(clock: AppClock())
    let old = try #require(model.pending[section])
    model.reset()
    let current = try #require(model.pending[section])
    model.applyPreview(nil, for: section, id: old)
    #expect(model.checkingCache.contains(section))
    let task = Task {
      model.applyPreview(nil, for: section, id: current)
    }
    task.cancel()
    await task.value
    #expect(model.checkingCache.contains(section))
    model.applyPreview(nil, for: section, id: current)
    #expect(model.checkingCache == Set(ReadLongevity.Section.allCases).subtracting([section]))
    #expect(model.pending[section] == current)
  }

  @Test func `effort changes schedule an immediate refresh and coalesce a burst into one follow up`() throws {
    let model = LongevityViewModel(clock: AppClock())
    try populate(model)
    model.receiveEffortChange()
    let current = try #require(model.pending[.heartPoints])
    #expect(model.heartPoints == trend(3.4, 9.2))
    model.receiveEffortChange()
    model.receiveEffortChange()
    #expect(model.pending[.heartPoints] == current)
    model.apply(.heartPoints(trend(6, 9.2)), id: current)
    let next = try #require(model.pending[.heartPoints])
    #expect(next != current && model.heartPoints == trend(6, 9.2))
    model.apply(.heartPoints(trend(7, 9.2)), id: next)
    #expect(model.pending.isEmpty && model.heartPoints == trend(7, 9.2))
  }

  @Test func `an empty read failure or authorization request replaces the heart points preview`() throws {
    let empty = ReadLongevity.Trend.summary(recent: nil, previous: nil)
    for result in [empty, .failed, .needsAuthorization] {
      let model = LongevityViewModel(clock: AppClock())
      let id = try #require(model.pending[.heartPoints])
      model.applyPreview(.heartPoints(trend(8, 5)), for: .heartPoints, id: id)
      model.apply(.heartPoints(result), id: id)
      #expect(model.heartPoints == result)
      #expect(model.pending[.heartPoints] == nil)
    }
  }

  @Test func `an empty period can coexist with optional requests and a retryable failure`() throws {
    let model = LongevityViewModel(clock: AppClock())
    let empty = ReadLongevity.Trend.summary(recent: nil, previous: nil)
    let fitness = ReadLongevity.Trend.summary(recent: .init(value: 39.1, days: 3), previous: nil)
    try model.apply(.restingHeartRate(empty), id: #require(model.pending[.restingHeartRate]))
    try model.apply(
      .fitness(fitness, age: .needsAuthorization, source: FitnessAge.source), id: #require(model.pending[.fitness])
    )
    try model.apply(.heartPoints(.needsAuthorization), id: #require(model.pending[.heartPoints]))
    try model.apply(.sleep(.failed, regularity: .failed), id: #require(model.pending[.sleep]))
    #expect(model.pending[.sleep] == nil)
    #expect(model.fitness == fitness && model.age == .needsAuthorization)
    #expect(model.heartPoints == .needsAuthorization)
    #expect(model.effortObservationID == nil)
    for locale in ["zh-Hans", "de"] {
      try render(model, locale: locale, width: 320, typeSize: .large, name: "optional")
    }
    model.retry(.sleep)
    #expect(model.pending[.sleep] != nil)
  }

  @Test(arguments: ["zh-Hans", "zh-Hant", "de", "en", "es", "fr", "ja", "ko"])
  func `mixed periods and insufficient records fit compact widths and accessibility sizes`(language: String) throws {
    let model = LongevityViewModel(clock: AppClock())
    try model.apply(
      .sleep(
        trend(388 * 60, 381 * 60),
        regularity: trend(68 * 60, 66 * 60, period: .thirtyDays, days: 17, previousDays: 11)
      ),
      id: #require(model.pending[.sleep])
    )
    try model.apply(
      .heartPoints(.summary(recent: .init(value: 3.4, days: 5), previous: nil)),
      id: #require(model.pending[.heartPoints])
    )
    try model.apply(
      .restingHeartRate(trend(59, 63, period: .sevenDays, days: 6, previousDays: 4)),
      id: #require(model.pending[.restingHeartRate])
    )
    try model.apply(
      .fitness(
        .summary(recent: .init(value: 38.7, days: 2), previous: .init(value: 39, days: 1)),
        age: .estimate(.years(37), actual: 39), source: FitnessAge.source
      ),
      id: #require(model.pending[.fitness])
    )
    try render(model, locale: language, width: 320, typeSize: .large, name: "narrow")
    try render(model, locale: language, width: 320, typeSize: .accessibility2, name: "narrow-large")
    try render(model, locale: language, width: 560, typeSize: .accessibility2, name: "large")
    try render(model, locale: language, width: 393, typeSize: .large, name: "light")
    try render(model, locale: language, width: 393, typeSize: .large, name: "dark")
  }

  @Test func `age cards render across palette boundaries and handle bounds without an exact comparison`() throws {
    for (actual, estimate) in [
      (39, FitnessAge.years(38)),
      (40, .years(42)),
      (59, .years(59)),
      (60, .years(58)),
      (22, .atMost(24)),
      (89, .atLeast(85)),
    ] {
      let model = LongevityViewModel(clock: AppClock())
      try populate(model, age: .estimate(estimate, actual: actual))
      try render(model, locale: "zh-Hans", width: 393, typeSize: .large, name: "age-\(actual)")
    }
  }

  private func trend(
    _ recent: Double, _ previous: Double, period: ReadLongevity.Period = .threeMonths,
    days: Int = 79, previousDays: Int = 61
  ) -> ReadLongevity.Trend {
    .comparison(
      period: period, recent: .init(value: recent, days: days), previous: .init(value: previous, days: previousDays)
    )
  }

  private func populate(
    _ model: LongevityViewModel, age: ReadLongevity.Age = .estimate(.years(37), actual: 39)
  ) throws {
    try model.apply(
      .sleep(trend(388 * 60, 381 * 60), regularity: trend(68 * 60, 66 * 60)),
      id: #require(model.pending[.sleep])
    )
    try model.apply(.heartPoints(trend(3.4, 9.2)), id: #require(model.pending[.heartPoints]))
    try model.apply(.restingHeartRate(trend(59, 63)), id: #require(model.pending[.restingHeartRate]))
    try model.apply(
      .fitness(trend(38.7, 38.7), age: age, source: FitnessAge.source),
      id: #require(model.pending[.fitness])
    )
  }

  private func render(
    _ model: LongevityViewModel, locale: String, width: CGFloat, typeSize: DynamicTypeSize, name: String
  ) throws {
    let content = LongevityContent(model: model, recommendedSleepHours: 7 ... 9, requesting: nil) { _ in }
      .padding(16)
      .background(Color(uiColor: .systemGroupedBackground))
      .environment(\.locale, Locale(identifier: locale))
      .environment(\.dynamicTypeSize, typeSize)
      .environment(\.colorScheme, name == "dark" ? .dark : .light)
    let renderer = ImageRenderer(content: content)
    renderer.proposedSize = ProposedViewSize(width: width, height: nil)
    let image = try #require(renderer.uiImage)
    #expect(image.size.width <= width && image.size.height > 0)
    if locale == "zh-Hans" || locale == "de" {
      try Attachment.record(#require(image.pngData()), named: "longevity-\(locale)-\(name).png")
    }
  }
}
