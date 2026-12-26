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
    let context = HealthDateContext(now: .now, calendar: .current)
    let sleep = SleepSummary(
      startDate: context.now.addingTimeInterval(-60),
      endDate: context.now,
      stageDurations: [.core: 60]
    )
    let live = HealthRefreshState(
      context: context,
      measurements: Dictionary(uniqueKeysWithValues: TodayHealthMetric.allCases.map {
        ($0, .init(reading: .empty, revision: UUID()))
      }),
      sleep: sleep
    )
    let plan = HealthRefreshPlan(
      request: .changes([.measurement(metric)]), previous: live, context: context
    )
    #expect(plan.metrics == [metric])
    #expect(plan.includesSleep == (metric == .heartRateVariability))
    #expect(plan.includesSleepHeartRate == (metric == .heartRate || metric == .heartRateVariability))
    #expect(plan.retained.synchronized == Set(TodayHealthMetric.allCases).subtracting([metric]))
    #expect(plan.retained.measurements == live.measurements.filter { $0.key != metric })
    #expect(plan.retained.snapshot.sleep == (metric == .heartRateVariability ? nil : sleep))
  }

  @Test func `sleep observation also refreshes HRV and preserves unrelated cards`() {
    let context = HealthDateContext(now: .now, calendar: .current)
    let live = HealthRefreshState(
      context: context,
      measurements: [.bloodOxygen: .init(reading: .empty, revision: UUID())],
      sleep: SleepSummary(
        startDate: context.now.addingTimeInterval(-60),
        endDate: context.now,
        stageDurations: [.core: 60]
      )
    )
    let sleepOnly = HealthRefreshPlan(request: .changes([.sleep]), previous: live, context: context)
    #expect(sleepOnly.metrics == [.heartRateVariability])
    #expect(sleepOnly.includesSleep)
    #expect(sleepOnly.includesSleepHeartRate)
    #expect(sleepOnly.retained.snapshot.sleep == nil)
    #expect(sleepOnly.retained.synchronized == live.synchronized)
    #expect(sleepOnly.retained.measurements == live.measurements)
  }

  @Test func `reusing sleep heart rate requires both verified revisions in the same local window`() {
    let context = HealthDateContext(now: .now, calendar: .current)
    let heart = UUID()
    let sleep = SleepSummaryRepository.RecentSleep()
    let assessment = TodayBaselineAssessment(todayValue: 62, status: .building, window: nil)
    let ready = SleepHeartRate.ready(
      assessment: assessment,
      readings: [.init(day: context.calendar.startOfDay(for: context.now), value: 62)], baseline: nil
    )
    var state = HealthRefreshState(
      context: context,
      measurements: [.heartRate: .init(reading: .empty, revision: heart)],
      sleepHistory: .verified(sleep), sleepHeartRate: ready
    )
    let plan = HealthRefreshPlan(
      request: .changes([.measurement(.heartRate)]), previous: state, context: context
    )
    #expect(plan.retained.sleepHistory.recent?.revision == sleep.revision)
    #expect(plan.retained.sleepHeartRate == .loading)
    #expect(plan.retained.snapshot.sleepHeartRate == nil)
    #expect(plan.reusableSleepHeartRate(heartRevision: heart, sleepRevision: sleep.revision) == ready)
    #expect(plan.reusableSleepHeartRate(heartRevision: UUID(), sleepRevision: sleep.revision) == nil)
    #expect(plan.reusableSleepHeartRate(heartRevision: heart, sleepRevision: UUID()) == nil)
    let unrelated = HealthRefreshPlan(
      request: .changes([.measurement(.bloodOxygen)]), previous: state, context: context
    )
    #expect(unrelated.retained.sleepHeartRate == ready)
    #expect(unrelated.retained.snapshot.sleepHeartRate == assessment)
    let tomorrow = HealthRefreshPlan(
      request: .automatic, previous: state, context: .init(
        now: context.now.addingTimeInterval(90000),
        calendar: context.calendar
      )
    )
    #expect(tomorrow.reusableSleepHeartRate(heartRevision: heart, sleepRevision: sleep.revision) == nil)
    state.sleepHeartRate = .failed
    #expect(state.snapshot.sleepHeartRate == nil)
    let retry = HealthRefreshPlan(request: .automatic, previous: state, context: context)
    #expect(retry.reusableSleepHeartRate(heartRevision: heart, sleepRevision: sleep.revision) == nil)
  }

  @Test func `partial updates catch up a shared input only if another scene advanced its revision`() {
    let context = HealthDateContext(now: .now, calendar: .current)
    let heart = UUID()
    let sleep = SleepSummaryRepository.RecentSleep()
    let state = HealthRefreshState(
      context: context,
      measurements: [
        .heartRate: .init(reading: .empty, revision: heart),
        .heartRateVariability: .init(reading: .empty, revision: UUID()),
        .restingHeartRate: .init(reading: .empty, revision: UUID()),
      ],
      sleepHistory: .verified(sleep)
    )
    var sleepOnly = HealthRefreshPlan(request: .changes([.sleep]), previous: state, context: context)
    sleepOnly.reconcileRetainedHeartRate(with: heart)
    #expect(sleepOnly.metrics == [.heartRateVariability])
    sleepOnly.reconcileRetainedHeartRate(with: UUID())
    #expect(sleepOnly.metrics == [.heartRateVariability, .heartRate])
    #expect(sleepOnly.retained.synchronized == [.restingHeartRate])

    var heartOnly = HealthRefreshPlan(
      request: .changes([.measurement(.heartRate)]), previous: state, context: context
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

  @Test func `a cold launch or a change of day, time zone or calendar requires a complete catch up`() throws {
    let now = try Date("2026-12-17T08:00:00Z", strategy: .iso8601)
    var tokyo = Calendar(identifier: .gregorian)
    tokyo.timeZone = try #require(TimeZone(identifier: "Asia/Tokyo"))
    let context = HealthDateContext(now: now, calendar: tokyo)
    var seoul = tokyo
    seoul.timeZone = try #require(TimeZone(identifier: "Asia/Seoul"))
    var japanese = Calendar(identifier: .japanese)
    japanese.timeZone = tokyo.timeZone
    let otherZone = HealthDateContext(now: now, calendar: seoul)
    let otherCalendar = HealthDateContext(now: now, calendar: japanese)
    // Equal UTC boundaries must not allow reuse after a calendar or time zone switch.
    #expect(otherZone.day.interval == context.day.interval)
    #expect(otherCalendar.day.interval == context.day.interval)

    let yesterday = HealthDateContext(now: now.addingTimeInterval(-86400), calendar: tokyo)
    let revision = UUID()
    for prior: HealthDateContext? in [yesterday, otherZone, otherCalendar, nil] {
      let previous = prior.map {
        HealthRefreshState(context: $0, measurements: [.heartRate: .init(reading: .empty, revision: revision)])
      }
      let plan = HealthRefreshPlan(request: .changes([.sleep]), previous: previous, context: context)
      #expect(plan.metrics == Set(TodayHealthMetric.allCases))
      #expect(plan.includesSleep)
      #expect(plan.retained.context == context)
      #expect(plan.retained.measurements.isEmpty)
      #expect(plan.reusableReading(for: .heartRate, revision: revision) == nil)
    }
  }

  @Test func `partial refresh advances the cutoff and a same day rollback discards even unchanged cards`() throws {
    let now = try Date("2026-12-17T08:00:00Z", strategy: .iso8601)
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    let start = HealthDateContext(now: now, calendar: calendar)
    let later = HealthDateContext(now: now.addingTimeInterval(3600), calendar: calendar)
    let revision = UUID()
    let state = HealthRefreshState(
      context: start,
      measurements: [.heartRate: .init(reading: .empty, revision: revision)]
    )
    let update = HealthRefreshPlan(request: .changes([.sleep]), previous: state, context: later)
    let retained = update.retained
    #expect(retained.context == later)
    #expect(retained.synchronized == [.heartRate])

    let rollback = HealthRefreshPlan(request: .changes([.sleep]), previous: retained, context: start)
    #expect(rollback.metrics == Set(TodayHealthMetric.allCases))
    #expect(rollback.includesSleep)
    #expect(rollback.retained.measurements.isEmpty)
    #expect(rollback.reusableReading(for: .heartRate, revision: revision) == nil)
  }

  @Test func `revalidation reuses verified non-failed readings from the same day and time zone`() {
    let context = HealthDateContext(now: .now, calendar: .current)
    let revision = UUID()
    let sample = BloodOxygenSample(saturation: 0.98, date: context.now)
    let live = HealthRefreshState(
      context: context,
      measurements: [
        .bloodOxygen: .init(reading: .bloodOxygen(sample), revision: revision, firstExpiringSample: sample.date),
        .heartRate: .init(reading: .failed, revision: revision),
        .respiratoryRate: .init(reading: .empty, revision: revision),
      ],
      sleep: SleepSummary(
        startDate: context.now.addingTimeInterval(-60),
        endDate: context.now,
        stageDurations: [.core: 60]
      )
    )

    let plan = HealthRefreshPlan(request: .automatic, previous: live, context: context)
    #expect(plan.metrics == Set(TodayHealthMetric.allCases))
    #expect(plan.includesSleep)
    #expect(plan.retained.measurements.isEmpty)
    #expect(plan.retained.snapshot.sleep == nil)
    #expect(plan.reusableReading(for: .bloodOxygen, revision: revision)?.reading == .bloodOxygen(sample))
    #expect(plan.reusableReading(for: .respiratoryRate, revision: revision)?.reading == .empty)
    #expect(plan.reusableReading(for: .heartRate, revision: revision) == nil)
    // A failed local read still allows access to the committed trend.
    #expect(live.synchronized.contains(.heartRate))
    // A second window advanced the shared cursor before this scene reactivated.
    #expect(plan.reusableReading(for: .bloodOxygen, revision: UUID()) == nil)
  }
}
