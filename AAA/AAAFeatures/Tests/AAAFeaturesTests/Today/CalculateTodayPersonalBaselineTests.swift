@testable import AACUseCases
import AANModels
import Foundation
import Testing

struct CalculateTodayPersonalBaselineTests {
  private var calendar: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    return calendar
  }

  private var midnight: Date {
    Date(timeIntervalSince1970: 1_767_225_600)
  }

  @Test(arguments: [20, 21])
  func `counts valid completed days within the rolling window`(validDays: Int) throws {
    let calculator = try calculator()
    var samples = ((29 - validDays) ... 28).flatMap { day in
      [restingHeartRate(95, day: -day, hour: 7), restingHeartRate(60, day: -day, hour: 10)]
    }
    samples += [
      restingHeartRate(60, day: -29),
      restingHeartRate(90, hour: 7),
      restingHeartRate(65, hour: 10),
    ]

    let reading = calculator.restingHeartRate(samples)
    #expect(reading.assessment.todayValue == 65)
    let expectedMedian: Double? = validDays == 20 ? nil : 60
    #expect(reading.baseline?.range.median == expectedMedian)
    if validDays == 21 {
      let baseline = try #require(reading.baseline)
      #expect(baseline.validDays == 21)
      #expect(baseline.history == DateInterval(start: calculator.queryInterval.start, end: midnight))
      #expect(baseline.calculatedAt == calculator.queryInterval.end)
      #expect(baseline.timeZone == calendar.timeZone)
      #expect(baseline.recordingDuration == nil)
    }
    let expected: TodayBaselineAssessment.Status = validDays == 20 ? .building :
      .compared(difference: 5, position: .aboveRange)
    #expect(reading.assessment.status == expected)
  }

  @Test(arguments: zip(
    [4, 5, 9, 10, 20, 21],
    [PersonalHealthBaseline.Window?.none, .oneWeek, .oneWeek, .twoWeeks, .twoWeeks, .fourWeeks]
  ))
  func `selects the longest qualifying window without counting today or duplicate readings`(
    days: Int,
    expected: PersonalHealthBaseline.Window?
  ) throws {
    let calculator = try calculator()
    let history = (1 ... days).flatMap { day in
      [restingHeartRate(80, day: -day, hour: 7), restingHeartRate(60, day: -day, hour: 8)]
    }
    let reading = calculator.restingHeartRate(history + [restingHeartRate(65)])

    #expect(reading.assessment.window == expected)
    #expect(reading.baseline?.window == expected)
    guard expected != nil else {
      #expect(reading.baseline == nil)
      #expect(reading.assessment.status == .building)
      return
    }
    #expect(reading.assessment.status == .compared(difference: 5, position: .aboveRange))
  }

  @Test func `weekly percentiles include the oldest midnight and exclude older days and today`() throws {
    let calculator = try calculator()
    let reading = calculator.restingHeartRate([
      restingHeartRate(110, day: -9),
      restingHeartRate(120, day: -8, hour: 23),
      restingHeartRate(50, day: -7, hour: 0),
      restingHeartRate(60, day: -5),
      restingHeartRate(70, day: -4),
      restingHeartRate(80, day: -2),
      restingHeartRate(90, day: -1),
      restingHeartRate(85, hour: 0),
    ])

    let baseline = try #require(reading.baseline)
    #expect(baseline.window == .oneWeek)
    #expect(baseline.validDays == 5)
    #expect(baseline.history == DateInterval(start: date(day: -7, hour: 0), end: midnight))
    #expect(baseline.range == HealthBaselineRange(lowerBound: 54, median: 70, upperBound: 86))
    #expect(reading.assessment.status == .compared(difference: 15, position: .withinRange))
  }

  @Test(arguments: zip(
    [51.0, 52.0, 68.0, 69.0],
    [
      TodayBaselineAssessment.Position.belowRange,
      .withinRange,
      .withinRange,
      .aboveRange,
    ]
  ))
  func `compares against the median and inclusive 10th and 90th percentiles`(
    value: Double,
    position: TodayBaselineAssessment.Position
  ) throws {
    let calculator = try calculator()
    let history = (1 ... 21).map { restingHeartRate(Double(49 + $0), day: -$0) }
    let reading = calculator.restingHeartRate(history + [restingHeartRate(value)])

    #expect(reading.baseline?.range.lowerBound == 52)
    #expect(reading.baseline?.range.median == 60)
    #expect(reading.baseline?.range.upperBound == 68)
    #expect(reading.assessment.status == .compared(difference: value - 60, position: position))
  }

  @Test func `HRV uses comparable samples for both the current and historical daily medians`() throws {
    let calculator = try calculator()
    var samples = (1 ... 21).flatMap { day in
      [
        hrv(40, day: -day, hour: 10),
        hrv(60, day: -day, hour: 11),
        hrv(120, day: -day, hour: 10, source: "other app"),
        hrv(120, day: -day, hour: 10, device: "other watch"),
        hrv(120, day: -day, hour: 10, duration: 30),
        hrv(.nan, day: -day, hour: 10),
      ]
    }
    samples += (1 ... 20).map { hrv(120, day: -$0, hour: 9) }
    samples += [hrv(99, hour: 9), hrv(38, hour: 10), hrv(58, hour: 11), hrv(99, hour: 12)]

    let reading = calculator.heartRateVariability(samples, asleepByWakeDay: sleepDays(from: 9, to: 12))
    #expect(reading.latest?.sdnnMilliseconds == 58)
    #expect(reading.assessment.todayValue == 48)
    #expect(reading.assessment.status == .compared(difference: -2, position: .belowRange))
  }

  @Test(arguments: zip(
    [4, 5, 9, 10, 20, 21],
    [PersonalHealthBaseline.Window?.none, .oneWeek, .oneWeek, .twoWeeks, .twoWeeks, .fourWeeks]
  ))
  func `HRV windows count wake days across varying sleep hours and exclude the current night`(
    nights: Int, expected: PersonalHealthBaseline.Window?
  ) throws {
    let calculator = try calculator()
    var sleep: [Date: [DateInterval]] = [:]
    var samples: [SourcedHealthSample<HeartRateVariabilitySample>] = []
    for offset in 0 ... nights {
      let day = date(day: -offset, hour: 0)
      let hour = offset.isMultiple(of: 2) ? -1 : 9
      sleep[day] = [DateInterval(start: date(day: -offset, hour: hour - 1), end: date(day: -offset, hour: hour + 2))]
      samples.append(hrv(offset == 0 ? 85 : 40, day: -offset, hour: hour))
    }
    let reading = calculator.heartRateVariability(samples, asleepByWakeDay: sleep)
    #expect(reading.assessment.window == expected)
    #expect(reading.assessment.todayValue == 85)
    #expect(reading.assessment.baselineMedian == (expected == nil ? nil : 40))
    #expect(reading.baseline?.range.median == reading.assessment.baselineMedian)
  }

  @Test func `short HRV windows still require matching source device and duration`() throws {
    let calculator = try calculator()
    var samples = (1 ... 4).map { hrv(50, day: -$0, hour: 10) }
    samples += [
      hrv(50, day: -5, hour: 10, source: "other app"),
      hrv(50, day: -5, hour: 10, device: "other watch"),
      hrv(50, day: -5, hour: 10, duration: 44),
      hrv(50, day: -5, hour: 10, duration: 0),
      hrv(50, day: -5, hour: 9),
      hrv(60, hour: 10),
    ]
    #expect(calculator.heartRateVariability(samples, asleepByWakeDay: sleepDays(from: 9, to: 12)).baseline == nil)

    samples.append(hrv(50, day: -5, hour: 10, duration: 45))
    #expect(calculator.heartRateVariability(samples, asleepByWakeDay: sleepDays(from: 9, to: 12)).baseline?
      .window == .oneWeek)
  }

  @Test(arguments: [false, true])
  func `HRV compares sleep independently of a later daytime device and duration`(hasNightReading: Bool) throws {
    let calculator = try calculator()
    let nights = (1 ... 26).map { hrv(40, day: -$0, hour: 3) }
    let mornings = (1 ... 2).flatMap { day in
      (1 ... 20).map { hrv(Double($0), day: -day, hour: 10) }
    }
    let latest = hrv(80, hour: 11, source: "phone", device: "other", duration: 300)
    let current = hasNightReading ? [hrv(54, hour: 3), latest] : [latest]

    let reading = calculator.heartRateVariability(
      nights + mornings + current,
      asleepByWakeDay: sleepDays(from: 0, to: 6)
    )

    #expect(reading.baseline?.range.median == 40)
    #expect(reading.baseline?.validDays == 26)
    #expect(reading.baseline?.recordingDuration == 60)
    #expect(reading.baseline?.sourceIdentifier == "watch")
    #expect(reading.baseline?.deviceIdentifier == "device")
    #expect(reading.latest == latest.sample)
    #expect(reading.assessment.todayValue == (hasNightReading ? 54 : nil))
    let expected: TodayBaselineAssessment.Status = hasNightReading ?
      .compared(difference: 14, position: .aboveRange) : .noCurrentReading
    #expect(reading.assessment.status == expected)
  }

  @Test func `a recording must fit entirely within continuous sleep even at stage boundaries`() throws {
    let calculator = try calculator()
    let sleep = try #require(SleepSession(stages: [
      .init(interval: DateInterval(start: date(day: -1, hour: 22), end: midnight), state: .core),
      .init(interval: DateInterval(start: midnight, end: date(day: 0, hour: 2)), state: .deep),
      .init(interval: DateInterval(start: date(day: 0, hour: 2), end: date(day: 0, hour: 4)), state: .awake),
      .init(interval: DateInterval(start: date(day: 0, hour: 4), end: date(day: 0, hour: 5)), state: .rem),
      .init(interval: DateInterval(start: date(day: 0, hour: 7), end: date(day: 0, hour: 8)), state: .asleep),
    ]))
    let samples = [
      hrv(10, day: -1, hour: 23), hrv(20, hour: 0), hrv(30, hour: 2),
      hrv(100, hour: 3), hrv(100, hour: 4), hrv(100, hour: 6), hrv(100, hour: 7), hrv(40, hour: 8),
    ]
    for ordered in [samples, Array(samples.reversed())] {
      let reading = calculator.heartRateVariability(ordered, asleepByWakeDay: [midnight: sleep.asleepIntervals])
      #expect(reading.dailyValues == [midnight: 25])
    }
  }

  @Test func `point readings use half open sleep intervals and only match other points`() throws {
    let calculator = try calculator()
    let readings = [
      hrv(20, hour: 1, duration: 0),
      hrv(100, hour: 2, duration: 10),
      hrv(40, hour: 3, duration: 0),
      hrv(100, hour: 4, duration: 0),
    ]
    let result = calculator.heartRateVariability(readings, asleepByWakeDay: sleepDays(from: 1, to: 4))
    #expect(result.assessment.todayValue == 30)
    #expect(result.latest?.sdnnMilliseconds == 100)
  }

  @Test func `an older reading is kept without a daily comparison`() throws {
    let calculator = try calculator()
    let history = (1 ... 21).map { restingHeartRate(60, day: -$0) }

    let reading = calculator.restingHeartRate(history)

    #expect(reading.latest == history.first?.sample)
    #expect(reading.assessment.todayValue == nil)
    #expect(reading.assessment.status == .noCurrentReading)
    #expect(reading.baseline?.range.lowerBound == 60)
    #expect(reading.baseline?.range.median == 60)
    #expect(reading.baseline?.range.upperBound == 60)
  }

  @Test func `window boundaries fall on local midnights across daylight saving time`() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "America/Los_Angeles"))
    let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 3, day: 9, hour: 12)))
    let interval = DateInterval(start: now.addingTimeInterval(-7 * 86400), end: now)
    let calculator = try #require(CalculateTodayPersonalBaseline(recentInterval: interval, calendar: calendar))

    #expect(calendar.dateComponents([.day], from: calculator.queryInterval.start, to: calendar.startOfDay(for: now))
      .day == 28)
    #expect(calendar.component(.hour, from: calculator.queryInterval.start) == 0)
    #expect(calendar.component(.minute, from: calculator.queryInterval.start) == 0)
    #expect(calculator.queryInterval.end == now)
  }

  @Test func `a midnight clock jump keeps the entire oldest baseline day`() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "America/Santiago"))
    let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 9, day: 6, hour: 12)))
    let expected = try #require(calendar.date(from: DateComponents(year: 2026, month: 8, day: 9)))
    let calc = try #require(CalculateTodayPersonalBaseline(
      recentInterval: DateInterval(start: now.addingTimeInterval(-7 * 86400), end: now), calendar: calendar
    ))
    #expect(calc.queryInterval.start == expected)
  }
}

private extension CalculateTodayPersonalBaselineTests {
  func calculator() throws -> CalculateTodayPersonalBaseline {
    let interval = DateInterval(start: midnight.addingTimeInterval(-7 * 86400), end: date(day: 0, hour: 12))
    return try #require(CalculateTodayPersonalBaseline(recentInterval: interval, calendar: calendar))
  }

  func date(day: Int, hour: Int) -> Date {
    midnight.addingTimeInterval(Double(day * 86400 + hour * 3600))
  }

  func restingHeartRate(
    _ value: Double,
    day: Int = 0,
    hour: Int = 8
  ) -> SourcedHealthSample<RestingHeartRateSample> {
    .init(
      sample: .init(beatsPerMinute: value, date: date(day: day, hour: hour)),
      sourceIdentifier: "watch",
      deviceIdentifier: "device",
      duration: 0
    )
  }

  func sleepDays(from start: Int, to end: Int) -> [Date: [DateInterval]] {
    Dictionary(uniqueKeysWithValues: (-28 ... 0).map { day in
      (date(day: day, hour: 0), [DateInterval(start: date(day: day, hour: start), end: date(day: day, hour: end))])
    })
  }

  func hrv(
    _ value: Double,
    day: Int = 0,
    hour: Int,
    source: String = "watch",
    device: String = "device",
    duration: TimeInterval = 60
  ) -> SourcedHealthSample<HeartRateVariabilitySample> {
    .init(
      sample: .init(sdnnMilliseconds: value, date: date(day: day, hour: hour)),
      sourceIdentifier: source,
      deviceIdentifier: device,
      duration: duration
    )
  }
}
