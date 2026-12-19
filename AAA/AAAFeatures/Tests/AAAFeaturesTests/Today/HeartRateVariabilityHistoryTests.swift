@testable import AACUseCases
import AANModels
import Foundation
import Testing

struct HeartRateVariabilityHistoryTests {
  private let metric = TodayHealthMetric.heartRateVariability
  private let calendar = Calendar.current

  @Test func `new measurements and deletions update the computed range`() throws {
    let now = Date.now
    let today = calendar.startOfDay(for: now)
    let original = try history(21, endingAt: today, hour: 4, value: 50)
    let extra = try history(26, endingAt: today, hour: 2, value: 90)
    let read = try #require(ReadTodayHealth(now: now, calendar: calendar))
    #expect(read(metric, from: original).baseline?.range.median == 50)
    #expect(read(metric, from: original + extra).baseline?.range.median == 90)
    #expect(read(metric, from: original + extra.prefix(20)).baseline?.range.median == 50)
    #expect(read(metric, from: Array(original.prefix(20))).baseline?.window == .twoWeeks)
  }

  @Test func `shows the latest HRV separately from the comparable daily median`() throws {
    let now = Date.now
    let today = calendar.startOfDay(for: now)
    let past = try history(21, endingAt: today, hour: 0, value: 40)
    let latestDate = today.addingTimeInterval(min(1, now.timeIntervalSince(today) / 2))
    let current = [
      measurement(metric, value: 50, date: today, duration: 60),
      measurement(metric, value: 70, date: latestDate, duration: 60),
    ]
    let read = try #require(ReadTodayHealth(now: now, calendar: calendar))
    let result = read(metric, from: current + past)
    guard case let .heartRateVariability(latest, assessment) = result.reading else {
      Issue.record("Missing HRV reading")
      return
    }
    #expect(latest == HeartRateVariabilitySample(sdnnMilliseconds: 70, date: latestDate))
    #expect(assessment.todayValue == 60)
    #expect(assessment.status == .compared(difference: 20, position: .aboveRange))
    #expect(result.baseline?.range.median == 40)
  }

  private func history(_ days: Int, endingAt today: Date, hour: Int, value: Double) throws -> [HealthMeasurement] {
    try (1 ... days).map { offset in
      let day = try #require(calendar.date(byAdding: .day, value: -offset, to: today))
      let date = try #require(calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day))
      return measurement(metric, value: value, date: date, duration: 60)
    }
  }
}
