@testable import AACUseCases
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
    #expect(sleepOnly.retained.snapshot.sleep == nil)
    #expect(sleepOnly.retained.synchronized == live.synchronized)
    #expect(sleepOnly.retained.measurements == live.measurements)

    let connect = HealthRefreshPlan(request: .connect(.sleep), previous: live, now: now, calendar: calendar)
    #expect(connect.requestsSleepAuthorization)
    #expect(connect.includesSleep)
    #expect(connect.metrics == [.heartRateVariability])
    #expect(connect.retained.measurements == live.measurements)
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
