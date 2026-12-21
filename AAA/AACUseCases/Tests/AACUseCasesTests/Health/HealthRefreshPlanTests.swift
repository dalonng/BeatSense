@testable import AACUseCases
@testable import AAJServices
import AANModels
import Foundation
import Testing

struct HealthRefreshPlanTests {
  @Test(arguments: TodayHealthMetric.allCases)
  func `only HRV notifications also require sleep reconciliation`(
    metric: TodayHealthMetric
  ) {
    let now = Date.now
    let calendar = Calendar.current
    let sleep = SleepSummary(startDate: now.addingTimeInterval(-60), endDate: now, stageDurations: [.core: 60])
    let live = HealthRefreshState(
      day: calendar.startOfDay(for: now), timeZone: calendar.timeZone,
      measurements: Dictionary(uniqueKeysWithValues: TodayHealthMetric.allCases.map {
        ($0, .init(reading: .empty, revision: UUID()))
      }),
      sleep: sleep
    )
    let plan = HealthRefreshPlan(
      request: .changes([.measurement(metric)]), previous: live, now: now, calendar: calendar
    )
    #expect(plan.metrics == [metric])
    #expect(plan.includesSleep == (metric == .heartRateVariability))
    #expect(plan.includesSleepHeartRate == (metric == .heartRate || metric == .heartRateVariability))
    #expect(plan.retained.synchronized == Set(TodayHealthMetric.allCases).subtracting([metric]))
    #expect(plan.retained.measurements == live.measurements.filter { $0.key != metric })
    #expect(plan.retained.snapshot.sleep == (metric == .heartRateVariability ? nil : sleep))
  }

  @Test func `sleep observation and authorization also refresh HRV and preserve unrelated cards`() {
    let now = Date.now
    let calendar = Calendar.current
    let live = HealthRefreshState(
      day: calendar.startOfDay(for: now), timeZone: calendar.timeZone,
      measurements: [.bloodOxygen: .init(reading: .empty, revision: UUID())],
      sleep: SleepSummary(startDate: now.addingTimeInterval(-60), endDate: now, stageDurations: [.core: 60])
    )
    let sleepOnly = HealthRefreshPlan(request: .changes([.sleep]), previous: live, now: now, calendar: calendar)
    #expect(sleepOnly.metrics == [.heartRateVariability])
    #expect(sleepOnly.includesSleepHeartRate)
    #expect(sleepOnly.retained.snapshot.sleep == nil)
    #expect(sleepOnly.retained.synchronized == live.synchronized)
    #expect(sleepOnly.retained.measurements == live.measurements)

    let connect = HealthRefreshPlan(request: .connect(.sleep), previous: live, now: now, calendar: calendar)
    #expect(connect.requestsSleepAuthorization)
    #expect(connect.includesSleep)
    #expect(connect.metrics == [.heartRateVariability])
    #expect(connect.retained.measurements == live.measurements)
  }

  @Test func `reusing sleep heart rate requires both verified revisions in the same local window`() {
    let now = Date.now
    let calendar = Calendar.current
    let heart = UUID()
    let sleep = SleepSummaryRepository.RecentSleep()
    let assessment = TodayBaselineAssessment(todayValue: 62, status: .building, window: nil)
    let ready = SleepHeartRate.ready(
      assessment: assessment,
      readings: [.init(day: calendar.startOfDay(for: now), value: 62)], baseline: nil
    )
    var state = HealthRefreshState(
      day: calendar.startOfDay(for: now), timeZone: calendar.timeZone,
      measurements: [.heartRate: .init(reading: .empty, revision: heart)],
      sleepHistory: .verified(sleep), sleepHeartRate: ready
    )
    let plan = HealthRefreshPlan(
      request: .changes([.measurement(.heartRate)]), previous: state, now: now, calendar: calendar
    )
    #expect(plan.retained.sleepHistory.recent?.revision == sleep.revision)
    #expect(plan.retained.sleepHeartRate == .loading)
    #expect(plan.retained.snapshot.sleepHeartRate == nil)
    #expect(plan.reusableSleepHeartRate(heartRevision: heart, sleepRevision: sleep.revision) == ready)
    #expect(plan.reusableSleepHeartRate(heartRevision: UUID(), sleepRevision: sleep.revision) == nil)
    #expect(plan.reusableSleepHeartRate(heartRevision: heart, sleepRevision: UUID()) == nil)
    let unrelated = HealthRefreshPlan(
      request: .changes([.measurement(.bloodOxygen)]), previous: state, now: now, calendar: calendar
    )
    #expect(unrelated.retained.sleepHeartRate == ready)
    #expect(unrelated.retained.snapshot.sleepHeartRate == assessment)
    let tomorrow = HealthRefreshPlan(
      request: .automatic, previous: state, now: now.addingTimeInterval(90000), calendar: calendar
    )
    #expect(tomorrow.reusableSleepHeartRate(heartRevision: heart, sleepRevision: sleep.revision) == nil)
    state.sleepHeartRate = .failed
    #expect(state.snapshot.sleepHeartRate == nil)
    let retry = HealthRefreshPlan(request: .automatic, previous: state, now: now, calendar: calendar)
    #expect(retry.reusableSleepHeartRate(heartRevision: heart, sleepRevision: sleep.revision) == nil)
    state.sleepHeartRate = .needsAuthorization
    #expect(state.snapshot.sleepHeartRate == nil)
  }

  @Test func `partial updates catch up a shared input only if another scene advanced its revision`() {
    let now = Date.now
    let calendar = Calendar.current
    let heart = UUID()
    let sleep = SleepSummaryRepository.RecentSleep()
    let state = HealthRefreshState(
      day: calendar.startOfDay(for: now), timeZone: calendar.timeZone,
      measurements: [
        .heartRate: .init(reading: .empty, revision: heart),
        .heartRateVariability: .init(reading: .empty, revision: UUID()),
        .restingHeartRate: .init(reading: .empty, revision: UUID()),
      ],
      sleepHistory: .verified(sleep)
    )
    var sleepOnly = HealthRefreshPlan(request: .changes([.sleep]), previous: state, now: now, calendar: calendar)
    sleepOnly.reconcileRetainedHeartRate(with: heart)
    #expect(sleepOnly.metrics == [.heartRateVariability])
    sleepOnly.reconcileRetainedHeartRate(with: UUID())
    #expect(sleepOnly.metrics == [.heartRateVariability, .heartRate])
    #expect(sleepOnly.retained.synchronized == [.restingHeartRate])

    var heartOnly = HealthRefreshPlan(
      request: .changes([.measurement(.heartRate)]), previous: state, now: now, calendar: calendar
    )
    heartOnly.reconcileRetainedSleep(with: sleep.revision)
    #expect(!heartOnly.includesSleep)
    #expect(heartOnly.metrics == [.heartRate])
    heartOnly.reconcileRetainedSleep(with: UUID())
    #expect(heartOnly.includesSleep)
    #expect(heartOnly.retained.sleepHistory.recent == nil)
    #expect(heartOnly.metrics == [.heartRateVariability, .heartRate])
    #expect(heartOnly.retained.synchronized == [.restingHeartRate])
  }

  @Test func `a new day, time zone or cold launch requires a complete catch up even for a single notification`() {
    let now = Date.now
    let calendar = Calendar.current
    let revision = UUID()
    let stale = HealthRefreshState(
      day: calendar.startOfDay(for: now.addingTimeInterval(-90000)), timeZone: calendar.timeZone,
      measurements: [.heartRate: .init(reading: .empty, revision: revision)]
    )
    let differentZone = HealthRefreshState(
      day: calendar.startOfDay(for: now),
      timeZone: TimeZone(secondsFromGMT: calendar.timeZone.secondsFromGMT(for: now) == 0 ? 3600 : 0),
      measurements: stale.measurements
    )
    for previous in [stale, differentZone, HealthRefreshState()] {
      let plan = HealthRefreshPlan(request: .changes([.sleep]), previous: previous, now: now, calendar: calendar)
      #expect(plan.metrics == Set(TodayHealthMetric.allCases))
      #expect(plan.includesSleep)
      #expect(plan.retained.synchronized.isEmpty)
      #expect(plan.retained.measurements.isEmpty)
      #expect(plan.reusableReading(for: .heartRate, revision: revision) == nil)
    }
  }

  @Test func `revalidation reuses verified non-failed readings from the same day and time zone`() {
    let now = Date.now
    let calendar = Calendar.current
    let revision = UUID()
    let sample = BloodOxygenSample(saturation: 0.98, date: now)
    let live = HealthRefreshState(
      day: calendar.startOfDay(for: now),
      timeZone: calendar.timeZone,
      measurements: [
        .bloodOxygen: .init(reading: .bloodOxygen(sample), revision: revision, firstExpiringSample: sample.date),
        .heartRate: .init(reading: .failed, revision: revision),
        .respiratoryRate: .init(reading: .empty, revision: revision),
      ]
    )

    let plan = HealthRefreshPlan(request: .automatic, previous: live, now: now, calendar: calendar)
    #expect(plan.metrics == Set(TodayHealthMetric.allCases))
    #expect(plan.reusableReading(for: .bloodOxygen, revision: revision)?.reading == .bloodOxygen(sample))
    #expect(plan.reusableReading(for: .respiratoryRate, revision: revision)?.reading == .empty)
    #expect(plan.reusableReading(for: .heartRate, revision: revision) == nil)
    // A failed local read still allows access to the committed trend.
    #expect(live.synchronized.contains(.heartRate))
    // A second window advanced the shared cursor before this scene reactivated.
    #expect(plan.reusableReading(for: .bloodOxygen, revision: UUID()) == nil)
  }
}
