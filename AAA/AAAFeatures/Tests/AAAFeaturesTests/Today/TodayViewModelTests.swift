@testable import AAAFeatures
import AACUseCases
import AANModels
import Foundation
import Testing

@MainActor
struct TodayViewModelTests {
  private func makeModel() -> TodayViewModel {
    AppViewModel().today
  }

  private func sleepPreview() -> TodayHealthSnapshot {
    let date = Date.now
    let summary = SleepSummary(startDate: date.addingTimeInterval(-600), endDate: date, stageDurations: [.rem: 600])
    let cached = TodayBaselineAssessment(todayValue: 54, status: .building, window: nil)
    return TodayHealthSnapshot(readings: [.heartRate: .empty], sleep: summary, sleepHeartRate: cached)
  }

  @Test func `a VO2 Max preview retains the measurement date but cannot open a chart before verification`() {
    let model = makeModel()
    let date = Date.now.addingTimeInterval(-35 * 86400)
    let sample = VO2MaxSample(millilitersPerKilogramPerMinute: 42.6, date: date)
    let assessment = TodayBaselineAssessment(todayValue: 42.6, status: .building, window: nil)
    let reading = TodayHealthReading.vo2Max(sample, assessment: assessment)
    model.apply(.snapshot(.init(readings: [.vo2Max: reading], sleep: nil)))
    #expect(model.measurement(for: .vo2Max) == .baselineSample(value: 42.6, date: date, assessment: assessment))
    #expect(model.refreshID(for: .vo2Max) == nil)
    model.apply(.measurement(.vo2Max, reading))
    #expect(model.refreshID(for: .vo2Max) == model.refresh.loadID)
    model.calendarDidChange()
    #expect(model.measurement(for: .vo2Max) == .loading)
    #expect(model.refreshID(for: .vo2Max) == nil)
    model.apply(.measurement(.vo2Max, .empty))
    #expect(model.measurement(for: .vo2Max) == .empty)
    model.apply(.measurement(.vo2Max, .failed))
    #expect(model.measurement(for: .vo2Max) == .failed)
    #expect(model.refreshID(for: .vo2Max) == nil)
  }

  @Test func `sleep heart rate has no latest pulse fallback and does not replace resting heart rate`() {
    let model = makeModel()
    let day = Calendar.current.startOfDay(for: .now)
    let resting = TodayBaselineAssessment(todayValue: 61, status: .building, window: nil)
    model.apply(.readingMeasurements)
    model.apply(.measurement(
      .restingHeartRate,
      .restingHeartRate(.init(beatsPerMinute: 61, date: day), assessment: resting)
    ))
    model.apply(.measurement(.heartRate, .empty))
    #expect(model.sleepHeartRateMeasurement == .loading)
    let median = TodayBaselineAssessment(todayValue: 53.5, status: .building, window: nil)
    model.apply(.sleepHeartRate(.ready(assessment: median, readings: [.init(day: day, value: 53.5)], baseline: nil)))
    #expect(model.sleepHeartRateMeasurement == .baselineSample(value: nil, date: nil, assessment: median))

    let missing = TodayBaselineAssessment(todayValue: nil, status: .building, window: nil)
    let older = DailyHealthValue(day: day.addingTimeInterval(-86400), value: 53.5)
    model.apply(.sleepHeartRate(.ready(assessment: missing, readings: [older], baseline: nil)))
    #expect(model.sleepHeartRateMeasurement == .baselineSample(value: nil, date: nil, assessment: missing))
    model.apply(.sleepHeartRate(.failed))
    #expect(model.sleepHeartRateMeasurement == .failed)
    #expect(model.measurement(for: .restingHeartRate) == .baselineSample(value: 61, date: day, assessment: resting))
    #expect(model.measurement(for: .heartRate) == .empty)
    model.apply(.failed)
    #expect(model.sleepHeartRateMeasurement == .loading)
  }

  @Test func `sleep heart rate previews the baseline on Today while charts wait for the new series`() {
    let app = AppViewModel()
    let cached = TodayBaselineAssessment(
      todayValue: 54, status: .compared(difference: -2, position: .withinRange), window: .twoWeeks, baselineMedian: 56
    )
    let preview = RefreshHealthHistory.Update.snapshot(.init(readings: [:], sleep: nil, sleepHeartRate: cached))
    app.today.apply(preview)
    app.trends.apply(preview)
    #expect(!app.showsLaunchScreen)
    app.today.apply(.readingMeasurements)
    #expect(app.today.sleepHeartRateMeasurement == .baselineSample(value: nil, date: nil, assessment: cached))
    #expect(app.today.sleepHeartRate == .loading)
    #expect(app.trends.sleepHeartRate == .loading)

    let current = TodayBaselineAssessment(todayValue: nil, status: .building, window: nil)
    let verified = SleepHeartRate.ready(assessment: current, readings: [], baseline: nil)
    app.today.apply(.sleepHeartRate(verified))
    app.today.apply(preview)
    #expect(app.today.sleepHeartRateMeasurement == .baselineSample(value: nil, date: nil, assessment: current))
    #expect(app.today.sleepHeartRate == verified)
    app.today.apply(.sleepHeartRate(.loading))
    #expect(app.today.sleepHeartRateMeasurement == .loading)
  }

  @Test func `sleep heart rate preview expires on explicit reset or failed verification`() {
    let cached = TodayBaselineAssessment(todayValue: 54, status: .building, window: nil)
    let preview = RefreshHealthHistory.Update.snapshot(.init(readings: [:], sleep: nil, sleepHeartRate: cached))
    for (result, expected) in [
      (SleepHeartRate.loading, TodayViewModel.MeasurementState.loading),
      (.failed, .failed),
    ] {
      let model = makeModel()
      model.apply(preview)
      model.apply(.sleepHeartRate(result))
      #expect(model.sleepHeartRateMeasurement == expected)
    }
  }

  @Test func `a daily respiratory mean has no individual sample timestamp and waits for verification`() {
    let model = makeModel()
    let average = DailyHealthValue(day: Calendar.current.startOfDay(for: .now), value: 14.125)
    let reading = TodayHealthReading.respiratoryRateAverage(average)
    model.apply(.snapshot(.init(readings: [.respiratoryRate: reading], sleep: nil)))
    #expect(model.measurement(for: .respiratoryRate) == .respiratoryRateAverage(average))
    #expect(model.measurement(for: .respiratoryRate).timestamp == nil)
    #expect(model.refreshID(for: .respiratoryRate) == nil)
    model.apply(.measurement(.respiratoryRate, reading))
    #expect(model.refreshID(for: .respiratoryRate) == model.refresh.loadID)
    model.apply(.measurement(.respiratoryRate, .empty))
    #expect(model.measurement(for: .respiratoryRate) == .empty)
  }

  @Test func `each window keeps its own Today model across repeated accesses`() {
    let firstWindow = AppViewModel()
    let secondWindow = AppViewModel()
    let today = firstWindow.today
    today.apply(.readingMeasurements)

    #expect(firstWindow.today === today)
    #expect(firstWindow.today.phase == .ready)
    #expect(secondWindow.today !== today)
    #expect(secondWindow.today.phase == .loading)
  }

  @Test func `a metric failure or missing sleep leaves the other cards visible`() {
    let model = makeModel()
    let date = Date.now
    model.apply(.readingMeasurements)
    model.apply(.measurement(.bloodOxygen, .bloodOxygen(.init(saturation: 0.97, date: date))))
    model.apply(.measurement(.heartRate, .empty))
    model.apply(.measurement(.respiratoryRate, .failed))
    model.apply(.sleep(nil, durations: []))

    #expect(model.phase == .ready)
    #expect(model.sleepState == .empty)
    #expect(model.measurement(for: .bloodOxygen) == .sample(value: 0.97, date: date))
    #expect(model.measurement(for: .heartRate) == .empty)
    #expect(model.measurement(for: .respiratoryRate) == .failed)
    #expect(model.refreshID(for: .respiratoryRate) == nil)
    #expect(model.refreshID(for: .bloodOxygen) == model.refresh.loadID)
    model.apply(.sleepFailed)
    #expect(model.sleepState == .failed)
    model.apply(.sleep(nil, durations: []))
    #expect(model.sleepState == .empty)
    #expect(model.measurement(for: .bloodOxygen) == .sample(value: 0.97, date: date))
  }

  @Test func `a stage correction updates the chart even when the sleep summary is unchanged`() throws {
    let model = makeModel()
    model.apply(.readingMeasurements)
    let first = DateInterval(start: Date(timeIntervalSinceReferenceDate: 0), duration: 3600)
    let second = DateInterval(start: first.end, duration: 3600)
    let night = try #require(SleepSession(stages: [
      SleepSample(interval: first, state: .deep), SleepSample(interval: second, state: .core),
    ]))
    let corrected = try #require(SleepSession(stages: [
      SleepSample(interval: first, state: .core), SleepSample(interval: second, state: .deep),
    ]))
    #expect(night.summary == corrected.summary)
    model.apply(.sleep(night, durations: []))
    #expect(model.sleepState == .session(night))
    model.apply(.sleep(corrected, durations: []))
    #expect(model.sleepState == .session(corrected))
    model.apply(.sleep(nil, durations: []))
    #expect(model.sleepState == .empty)
  }
}

extension TodayViewModelTests {
  @Test func `a change of local day clears the previous main sleep before assessing the new night`() throws {
    let model = makeModel()
    let interval = DateInterval(start: .now, duration: 3600)
    let session = try #require(SleepSession(stages: [.init(interval: interval, state: .core)]))
    model.apply(.readingMeasurements)
    model.apply(.sleep(session, durations: []))
    #expect(model.sleepSummary == session.summary)
    #expect(model.sleepDurationPosition == nil)
    model.calendarDidChange()
    #expect(model.sleepState == .loading)
    #expect(model.sleepSummary == nil)
    #expect(model.sleepDurationPosition == nil)
  }

  @Test func `a calendar change invalidates baseline comparisons and every verified chart window immediately`() {
    let model = makeModel()
    let day = Calendar.current.startOfDay(for: .now)
    let assessment = TodayBaselineAssessment(
      todayValue: 50, status: .compared(difference: -2, position: .withinRange), window: .twoWeeks, baselineMedian: 52
    )
    model.apply(.readingMeasurements)
    model.apply(.measurement(.restingHeartRate, .restingHeartRate(
      .init(beatsPerMinute: 50, date: day), assessment: assessment
    )))
    model.apply(.measurement(.heartRateVariability, .heartRateVariability(
      .init(sdnnMilliseconds: 50, date: day), assessment: assessment
    )))
    model.apply(.measurement(.respiratoryRate, .respiratoryRateAverage(.init(day: day, value: 15))))
    model.apply(.measurement(.bloodOxygen, .bloodOxygen(.init(saturation: 0.97, date: day))))
    model.apply(.measurement(.heartRate, .empty))
    model.apply(.measurement(.vo2Max, .empty))
    for metric in TodayHealthMetric.allCases {
      #expect(model.refreshID(for: metric) == model.refresh.loadID)
    }

    model.calendarDidChange()
    #expect(model.phase == .ready)
    for metric in TodayHealthMetric.allCases {
      #expect(model.measurement(for: metric) == .loading)
      #expect(model.refreshID(for: metric) == nil)
    }
  }

  @Test func `a calendar change expires the launch preview but retains bundled references`() async {
    let model = makeModel()
    await model.loadHealthReferences()
    let references = model.healthReferences
    #expect(references.sleep != nil)
    let preview = sleepPreview()
    model.apply(.snapshot(preview))
    #expect(model.sleepHeartRateMeasurement != .loading)
    #expect(model.sleepSummary == preview.sleep)

    model.calendarDidChange()
    model.apply(.snapshot(preview))
    #expect(model.healthReferences == references)
    #expect(model.sleepSummary == nil)
    #expect(model.sleepHeartRateMeasurement == .loading)
    #expect(model.measurement(for: .heartRate) == .loading)
  }

  @Test func `revalidation keeps visible readings while advancing the detail refresh identity`() {
    let model = makeModel()
    let reading = RefreshHealthHistory.Update.measurement(
      .bloodOxygen,
      .bloodOxygen(.init(saturation: 0.97, date: .now))
    )
    model.apply(.readingMeasurements)
    model.apply(reading)
    let original = model.refreshID(for: .bloodOxygen)
    let card = model.measurement(for: .bloodOxygen)
    model.refresh.revalidate()
    #expect(model.measurement(for: .bloodOxygen) == card)
    #expect(model.refreshID(for: .bloodOxygen) == original)
    model.apply(reading)
    #expect(model.measurement(for: .bloodOxygen) == card)
    #expect(model.refreshID(for: .bloodOxygen) != original)
  }

  @Test func `a failed refresh clears visible readings until the next round`() {
    let model = makeModel()
    model.apply(.readingMeasurements)
    model.apply(.measurement(.bloodOxygen, .bloodOxygen(.init(saturation: 0.97, date: .now))))
    model.apply(.failed)
    #expect(model.phase == .failed)
    #expect(model.measurement(for: .bloodOxygen) == .loading)
    #expect(model.refreshID(for: .bloodOxygen) == nil)
    model.apply(.readingMeasurements)
    #expect(model.phase == .ready)
    #expect(model.measurement(for: .bloodOxygen) == .loading)
  }

  @Test func `a preview populates cards only until confirmed data arrives`() {
    let model = makeModel()
    let date = Date.now
    let sample = BloodOxygenSample(saturation: 0.97, date: date)
    let summary = SleepSummary(
      startDate: date.addingTimeInterval(-3600), endDate: date, stageDurations: [.core: 3600]
    )
    let snapshot = TodayHealthSnapshot(
      readings: [.bloodOxygen: .bloodOxygen(sample), .heartRate: .empty], sleep: summary
    )
    model.apply(.snapshot(snapshot))
    #expect(model.phase == .ready)
    #expect(model.sleepSummary == summary)
    #expect(model.sleepState == .loading)
    #expect(model.refreshID(for: .bloodOxygen) == nil)
    #expect(model.measurement(for: .bloodOxygen) == .sample(value: 0.97, date: date))

    model.apply(.readingMeasurements)
    #expect(model.sleepSummary == summary)
    model.apply(.measurement(.bloodOxygen, .bloodOxygen(sample)))
    #expect(model.refreshID(for: .bloodOxygen) == model.refresh.loadID)
    model.apply(.measurement(.heartRate, .failed))
    model.apply(.sleep(nil, durations: []))
    model.apply(.snapshot(snapshot))
    #expect(model.measurement(for: .heartRate) == .failed)
    #expect(model.sleepSummary == nil)
    #expect(model.sleepState == .empty)
    model.apply(.measurement(.bloodOxygen, .empty))
    #expect(model.measurement(for: .bloodOxygen) == .empty)
  }

  @Test func `backgrounding preserves the preview while a failed refresh clears it`() throws {
    let app = AppViewModel()
    let snapshot = sleepPreview()
    let cached = try #require(snapshot.sleepHeartRate)
    app.today.apply(.snapshot(snapshot))

    app.suspend()
    #expect(app.today.sleepSummary == snapshot.sleep)
    #expect(app.today.sleepHeartRateMeasurement == .baselineSample(value: nil, date: nil, assessment: cached))
    #expect(app.today.measurement(for: .heartRate) == .empty)

    app.today.apply(.failed)
    #expect(app.today.phase == .failed)
    #expect(app.today.sleepSummary == nil)
    #expect(app.today.sleepHeartRateMeasurement == .loading)
    #expect(app.today.measurement(for: .heartRate) == .loading)
  }
}

extension TodayViewModelTests {
  @Test func `static references leave a preview and its personal baseline untouched`() async {
    let model = makeModel()
    let date = Date.now
    let assessment = TodayBaselineAssessment(todayValue: 54, status: .building, window: nil)
    let reading = TodayHealthReading.restingHeartRate(.init(beatsPerMinute: 54, date: date), assessment: assessment)
    model.apply(.snapshot(.init(readings: [.restingHeartRate: reading], sleep: nil)))
    await model.loadHealthReferences()
    #expect(model.healthReferences[.restingHeartRate]?.bounds == 60 ... 100)
    #expect(model.healthReferences[.restingHeartRate]?.position(for: 54) == nil)
    #expect(model.measurement(for: .restingHeartRate) == .baselineSample(value: 54, date: date, assessment: assessment))
    #expect(model.refreshID(for: .restingHeartRate) == nil)
    #expect(model.sleepRecommendation == nil)
  }

  @Test func `a cancelled age lookup cannot publish a fallback or change the sleep state`() async {
    let model = makeModel()
    await model.loadHealthReferences()
    #expect(model.healthReferences.sleep != nil)
    await withTaskGroup(of: Void.self) { group in
      group.cancelAll()
      group.addTask { await model.loadSleepRecommendation() }
    }
    #expect(model.sleepRecommendation == nil)
    #expect(model.sleepState == .loading)
  }
}
