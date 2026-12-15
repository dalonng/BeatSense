@testable import AACUseCases
import AANModels
import Foundation
import Testing

struct HealthRefreshPlanTests {
  @Test func `a single observer refresh preserves unrelated live data and never reuses a failed metric`() {
    let now = Date.now
    let calendar = Calendar.current
    let sleep = SleepSummary(startDate: now.addingTimeInterval(-60), endDate: now, stageDurations: [.core: 60])
    let live = HealthRefreshState(
      day: calendar.startOfDay(for: now), timeZone: calendar.timeZone,
      readings: [.heartRate: .empty, .bloodOxygen: .empty], synchronized: [.heartRate, .bloodOxygen], sleep: sleep
    )
    let plan = HealthRefreshPlan(
      request: .changes([.measurement(.heartRate)]), previous: live, now: now, calendar: calendar
    )
    #expect(plan.metrics == [.heartRate])
    #expect(!plan.includesSleep)
    #expect(plan.retained.synchronized == [.bloodOxygen])
    #expect(plan.retained.snapshot.readings == [.bloodOxygen: .empty])
    #expect(plan.retained.snapshot.sleep == sleep)
    let sleepOnly = HealthRefreshPlan(request: .changes([.sleep]), previous: live, now: now, calendar: calendar)
    #expect(sleepOnly.metrics.isEmpty)
    #expect(sleepOnly.retained.snapshot.sleep == nil)
    #expect(sleepOnly.retained.synchronized == live.synchronized)
    #expect(sleepOnly.retained.readings == live.readings)
  }

  @Test func `a new day or a cold launch requires a complete catch up even for a single notification`() {
    let now = Date.now
    let calendar = Calendar.current
    let stale = HealthRefreshState(
      day: calendar.startOfDay(for: now.addingTimeInterval(-90000)), timeZone: calendar.timeZone,
      readings: [.heartRate: .empty], synchronized: [.heartRate]
    )
    for previous in [stale, HealthRefreshState()] {
      let plan = HealthRefreshPlan(request: .changes([.sleep]), previous: previous, now: now, calendar: calendar)
      #expect(plan.metrics == Set(TodayHealthMetric.allCases))
      #expect(plan.includesSleep)
      #expect(plan.retained.synchronized.isEmpty)
      #expect(plan.retained.readings.isEmpty)
      #expect(plan.reusableReadings.isEmpty)
    }
  }

  @Test func `revalidation reuses verified non-failed readings from the same day and time zone`() {
    let now = Date.now
    let calendar = Calendar.current
    let sample = BloodOxygenSample(saturation: 0.98, date: now)
    let live = HealthRefreshState(
      day: calendar.startOfDay(for: now),
      timeZone: calendar.timeZone,
      readings: [.bloodOxygen: .bloodOxygen(sample), .heartRate: .failed, .respiratoryRate: .empty],
      synchronized: [.bloodOxygen, .respiratoryRate]
    )

    let plan = HealthRefreshPlan(request: .automatic, previous: live, now: now, calendar: calendar)
    #expect(plan.metrics == Set(TodayHealthMetric.allCases))
    #expect(plan.reusableReadings == [.bloodOxygen: .bloodOxygen(sample), .respiratoryRate: .empty])
  }
}
