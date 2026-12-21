@testable import AACUseCases
import AANModels
import Foundation
import Testing

struct HeartRateVariabilityHistoryTests {
  private let metric = TodayHealthMetric.heartRateVariability
  private let today = Date(timeIntervalSince1970: 1_767_225_600)
  private var calendar: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    return calendar
  }

  @Test func `sleep corrections alone change the baseline and removing sleep preserves only the latest reading`(
  ) throws {
    let now = today.addingTimeInterval(12 * 3600)
    let trend = try #require(ReadDailyHealthTrend(now: now, calendar: calendar))
    let days = (0 ... 21).map { today.addingTimeInterval(-Double($0) * 86400) }
    let samples = days.flatMap { day in
      [
        measurement(metric, value: 50, date: day.addingTimeInterval(4 * 3600), duration: 60),
        measurement(metric, value: 90, date: day.addingTimeInterval(2 * 3600), duration: 60),
      ]
    }
    var sleep = Dictionary(uniqueKeysWithValues: days.map { day in
      (day, [DateInterval(start: day, duration: 5 * 3600)])
    })
    let initial = trend(metric, from: samples, asleepByWakeDay: sleep)
    #expect(initial.baseline?.range.median == 70)
    for day in days {
      sleep[day] = [DateInterval(start: day.addingTimeInterval(3 * 3600), duration: 2 * 3600)]
    }
    let corrected = trend(metric, from: samples, asleepByWakeDay: sleep)
    #expect(corrected.baseline?.range.median == 50)
    #expect(corrected.readings.last?.value == 50)
    sleep[days[21]] = nil
    #expect(trend(metric, from: samples, asleepByWakeDay: sleep).baseline?.window == .twoWeeks)
    let missing = trend(metric, from: samples, asleepByWakeDay: [:])
    #expect(missing.readings.isEmpty)
    #expect(missing.baseline == nil)
    let result = trend.readToday(metric, from: samples, asleepByWakeDay: [:])
    guard case let .heartRateVariability(latest, assessment) = result.reading else {
      Issue.record("Missing HRV reading")
      return
    }
    #expect(latest?.sdnnMilliseconds == 50)
    #expect(assessment.todayValue == nil)
    #expect(assessment.status == .building)
  }

  @Test func `the first chart night and oldest baseline night include their prior evening`() throws {
    let now = today.addingTimeInterval(12 * 3600)
    let trend = try #require(ReadDailyHealthTrend(now: now, calendar: calendar))
    let days = (0 ... 29).map { today.addingTimeInterval(-Double($0) * 86400) }
    let sleep = Dictionary(uniqueKeysWithValues: days.map { day in
      (day, [DateInterval(start: day.addingTimeInterval(-2 * 3600), duration: 8 * 3600)])
    })
    var samples = days.map { day in
      measurement(metric, value: day == today ? 50 : 40, date: day.addingTimeInterval(-3600), duration: 60)
    }
    samples.insert(measurement(metric, value: 70, date: today.addingTimeInterval(2 * 3600), duration: 60), at: 0)
    samples.insert(measurement(metric, value: 99, date: now.addingTimeInterval(-1), duration: 300), at: 0)
    let projected = trend(metric, from: samples, asleepByWakeDay: sleep)
    #expect(projected.readings.count == 30)
    #expect(projected.readings.first?.day == trend.interval.start)
    #expect(projected.readings.last?.value == 60)
    let visible = samples.filter { trend.readToday.queryInterval(for: metric).contains($0.endDate) }
    let result = trend.readToday(metric, from: visible, asleepByWakeDay: sleep)
    guard case let .heartRateVariability(latest, assessment) = result.reading else {
      Issue.record("Missing HRV reading")
      return
    }
    #expect(latest == HeartRateVariabilitySample(sdnnMilliseconds: 99, date: now.addingTimeInterval(-1)))
    #expect(assessment.todayValue == 60)
    #expect(assessment.status == .compared(difference: 20, position: .aboveRange))
    #expect(result.baseline == projected.baseline)
    #expect(result.baseline?.validDays == 28)
  }
}
