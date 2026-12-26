import AANModels
import Foundation

/// Two adjacent three-month periods, including today's visible records up to the query instant.
struct LongevityWindow {
  let interval: DateInterval
  let recentStart: Date
  let calendar: Calendar

  init?(now: Date, calendar: Calendar) {
    guard now.timeIntervalSinceReferenceDate.isFinite,
          let tomorrow = calendar.dateInterval(of: .day, for: now)?.end,
          let start = calendar.date(byAdding: .month, value: -6, to: tomorrow),
          let split = calendar.date(byAdding: .month, value: -3, to: tomorrow),
          start < split, split < now
    else {
      return nil
    }
    self.calendar = calendar
    interval = DateInterval(start: calendar.startOfDay(for: start), end: now)
    recentStart = calendar.startOfDay(for: split)
  }

  /// Keep the same daily readings as Trends. The HealthKit boundary guarantees newest-first ordering.
  func daily(_ metric: TodayHealthMetric, from measurements: [HealthMeasurement]) -> [Date: Double] {
    var daily: [Date: Double] = [:]
    for reading in measurements where reading.metric == metric && metric.isUsableForProjection(reading.value)
      && reading.endDate >= interval.start && reading.endDate < interval.end
    {
      let day = calendar.startOfDay(for: reading.endDate)
      if daily[day] == nil {
        daily[day] = reading.value
      }
    }
    return daily
  }

  func sleepDays(from nights: [SleepSummary]) -> [Date: LongevitySleepDay] {
    var daily: [Date: LongevitySleepDay] = [:]
    for night in nights where night.endDate >= interval.start && night.endDate < interval.end
      && night.startDate < night.endDate && night.asleepDuration > 0 && night.asleepDuration.isFinite
    {
      let day = calendar.startOfDay(for: night.endDate)
      let midpoint = night.startDate.addingTimeInterval(night.endDate.timeIntervalSince(night.startDate) / 2)
      // Compare local clock readings, including nights that cross midnight or a DST offset change.
      let parts = calendar.dateComponents([.hour, .minute, .second], from: midpoint)
      if let hour = parts.hour, let minute = parts.minute, let second = parts.second {
        daily[day] = LongevitySleepDay(
          duration: night.asleepDuration, midpoint: Double(hour * 3600 + minute * 60 + second)
        )
      }
    }
    return daily
  }

  /// Derive both sides of a corrected night from the merged wake days. Never bridge a missing night.
  func sleep(_ daily: [Date: LongevitySleepDay]) -> (duration: ReadLongevity.Trend, regularity: ReadLongevity.Trend) {
    var shifts: [Date: Double] = [:]
    for (day, night) in daily {
      guard let yesterday = calendar.date(byAdding: .day, value: -1, to: day),
            let previous = daily[calendar.startOfDay(for: yesterday)]
      else {
        continue
      }
      let delta = abs(night.midpoint - previous.midpoint)
      shifts[day] = min(delta, 24 * 3600 - delta)
    }
    return (trend(daily.mapValues(\.duration)), trend(shifts))
  }

  func trend(_ daily: [Date: Double]) -> ReadLongevity.Trend {
    func average(_ days: [Date]) -> ReadLongevity.Average? {
      var mean = MeasurementMean()
      for day in days {
        if let value = daily[day] {
          mean.add(value)
        }
      }
      return mean.value.map { .init(value: $0, days: days.count) }
    }
    let keys = daily.keys.sorted()
    return .comparison(
      recent: average(keys.filter { $0 >= recentStart }),
      previous: average(keys.filter { $0 < recentStart })
    )
  }

  static func fitnessAge(
    daily: [Date: Double], months: Int?, sex: FitnessReferenceSex?
  ) -> ReadLongevity.Age {
    guard let months, let sex else {
      return .profileMissing
    }
    let actual = months / 12
    guard FitnessAge.ageRange.contains(actual) else {
      return .outsideRange
    }
    // Product minimum, not a FRIEND inclusion criterion. One active day cannot stand for six months.
    guard daily.count >= FitnessAge.minimumDays, let median = healthPercentile(0.5, of: daily.values.sorted()) else {
      return .insufficient
    }
    guard let estimate = FitnessAge.estimate(vo2Max: median, sex: sex, age: actual) else {
      return .failed
    }
    return .estimate(estimate, actual: actual)
  }
}
