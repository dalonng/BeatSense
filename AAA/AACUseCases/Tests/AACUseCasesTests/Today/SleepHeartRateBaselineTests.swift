@testable import AACUseCases
import AANModels
import Foundation
import Testing

struct SleepHeartRateBaselineTests {
  @Test func `a night can cross midnight but individual recordings cannot cross awake gaps`() throws {
    let calculator = try calculator()
    let sleep = try #require(SleepSession(stages: [
      .init(interval: DateInterval(start: date(hour: -2), end: date()), state: .core),
      .init(interval: DateInterval(start: date(), end: date(hour: 2)), state: .deep),
      .init(interval: DateInterval(start: date(hour: 2), end: date(hour: 4)), state: .awake),
      .init(interval: DateInterval(start: date(hour: 4), end: date(hour: 6)), state: .rem),
    ]))
    let samples = [
      sample(40, hour: -2), sample(50, hour: 0, duration: 60), sample(60, hour: 2, duration: 30),
      sample(100, hour: 2), sample(100, hour: 3), sample(100, hour: 4, duration: 30),
      sample(70, hour: 6, duration: 10), sample(100, hour: 6), sample(100, hour: 10, source: "phone"),
    ]
    for ordered in [samples, Array(samples.reversed())] {
      let result = calculator.sleepHeartRate(ordered, asleepByWakeDay: [date(): sleep.asleepIntervals])
      #expect(result.latest?.beatsPerMinute == 70)
      #expect(result.dailyValues == [date(): 55])
      #expect(result.assessment.todayValue == 55)
      #expect(result.assessment.status == .building)
    }
  }

  @Test func `baseline gives each comparable wake day one vote regardless of sample count or duration`() throws {
    let calculator = try calculator()
    var samples = (1 ... 5).map { sample(Double(40 + $0 * 10), day: -$0, hour: -1) }
    samples += (0 ... 5).map { sample(50, day: -1, hour: $0, duration: 60) }
    samples += [
      sample(65, day: -6, source: "phone"), sample(64, day: -6, device: "other"),
      sample(63, day: -6, device: nil),
      sample(100, hour: 1, device: "other"), sample(100, hour: 2, source: "phone"),
      sample(75, hour: 3), sample(85, hour: 4, duration: 90), sample(100, hour: 10, device: "other"),
    ]
    let result = calculator.sleepHeartRate(samples, asleepByWakeDay: nights())
    let baseline = try #require(result.baseline)
    #expect(baseline.sourceIdentifier == "watch")
    #expect(baseline.deviceIdentifier == "model")
    #expect(baseline.recordingDuration == nil)
    #expect(baseline.validDays == 5)
    #expect(baseline.range == HealthBaselineRange(lowerBound: 54, median: 70, upperBound: 86))
    #expect(result.dailyValues[date(day: -6)] == nil)
    #expect(result.assessment.todayValue == 80)
    #expect(result.assessment.status == .compared(difference: 10, position: .withinRange))
  }

  @Test(arguments: zip(
    [4, 5, 9, 10, 20, 21],
    [PersonalHealthBaseline.Window?.none, .oneWeek, .oneWeek, .twoWeeks, .twoWeeks, .fourWeeks]
  ))
  func `only completed nights count toward the longest qualifying window`(
    count: Int, expected: PersonalHealthBaseline.Window?
  ) throws {
    let calculator = try calculator()
    let samples = (1 ... count).map { sample(60, day: -$0) } + [
      sample(80, day: -29, hour: -1), sample(90, hour: -1),
    ]
    let result = calculator.sleepHeartRate(samples, asleepByWakeDay: nights())
    #expect(result.dailyValues[date(day: -29)] == 80)
    #expect(result.assessment.todayValue == 90)
    #expect(result.assessment.window == expected)
    #expect(result.assessment.baselineMedian == (expected == nil ? nil : 60))
    #expect(result.baseline?.validDays == expected.map { min(count, $0.rawValue) })
  }

  @Test func `invalid or daytime heart rates never fill in for missing sleep data`() throws {
    let calculator = try calculator()
    let readings = [
      sample(.nan), sample(.infinity), sample(0), sample(-1),
      sample(80, duration: -1), sample(80, duration: .nan), sample(80, hour: 10),
    ]
    let history = (1 ... 5).map { sample(60, day: -$0) }
    let result = calculator.sleepHeartRate(readings + history, asleepByWakeDay: nights())
    #expect(result.latest == history.first?.sample)
    #expect(result.assessment.todayValue == nil)
    #expect(result.assessment.status == .noCurrentReading)
    let missing = calculator.sleepHeartRate(history, asleepByWakeDay: [:])
    #expect(missing.latest == nil)
    #expect(missing.dailyValues.isEmpty)
    #expect(missing.baseline == nil)
  }
}

private extension SleepHeartRateBaselineTests {
  func calculator() throws -> CalculateTodayPersonalBaseline {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    let interval = DateInterval(start: date(day: -7), end: date(hour: 12))
    return try #require(CalculateTodayPersonalBaseline(recentInterval: interval, calendar: calendar))
  }

  func date(day: Int = 0, hour: Int = 0) -> Date {
    Date(timeIntervalSinceReferenceDate: Double(day * 24 + hour) * 3600)
  }

  func nights() -> [Date: [DateInterval]] {
    Dictionary(uniqueKeysWithValues: (-29 ... 0).map { day in
      (date(day: day), [DateInterval(start: date(day: day, hour: -2), end: date(day: day, hour: 6))])
    })
  }

  func sample(
    _ value: Double, day: Int = 0, hour: Int = 2, duration: TimeInterval = 0,
    source: String = "watch", device: String? = "model"
  ) -> SourcedHealthSample<HeartRateSample> {
    .init(
      sample: HeartRateSample(beatsPerMinute: value, date: date(day: day, hour: hour)),
      sourceIdentifier: source, deviceIdentifier: device, duration: duration
    )
  }
}
