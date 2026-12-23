import AANModels
import AARFoundation
import Foundation

struct ReadDailyHealthTrend: Sendable {
  let interval: DateInterval
  let calendar: Calendar
  let queryInterval: DateInterval
  let readToday: ReadTodayHealth

  init?(now: Date, calendar: Calendar) {
    guard let today = calendar.dateInterval(of: .day, for: now),
          let firstDay = HealthHistory.trendStart(at: now, calendar: calendar),
          let readToday = ReadTodayHealth(now: now, calendar: calendar)
    else {
      return nil
    }
    interval = DateInterval(start: firstDay, end: today.end)
    queryInterval = DateInterval(start: firstDay, end: now)
    self.readToday = readToday
    self.calendar = calendar
  }

  /// Only cardio fitness needs the entire verified import for its baseline and detail chart.
  func queryInterval(for metric: TodayHealthMetric) -> DateInterval {
    metric == .vo2Max ? readToday.queryInterval(for: metric) : queryInterval
  }

  func interval(for metric: TodayHealthMetric) -> DateInterval {
    DateInterval(start: queryInterval(for: metric).start, end: interval.end)
  }

  /// Daily means consume every usable sample. Other projections retain deterministic latest-first ties.
  static func requiresNewestFirst(_ metric: TodayHealthMetric) -> Bool {
    switch metric {
    case .heartRate, .respiratoryRate: false
    case .heartRateVariability, .restingHeartRate, .bloodOxygen, .vo2Max: true
    }
  }

  func callAsFunction(
    _ metric: TodayHealthMetric,
    from measurements: [HealthMeasurement],
    asleepByWakeDay: [Date: [DateInterval]] = [:]
  ) -> HealthTrend {
    let timing = TodayLoadTrace.current?.start(.measurement(metric), .dailyTrend)
    defer { timing?.finish() }
    let comparison: ReadTodayHealth.Result? = switch metric {
    case .restingHeartRate, .heartRateVariability, .vo2Max:
      trendReading(for: metric, from: measurements, asleepByWakeDay: asleepByWakeDay)
    case .heartRate, .bloodOxygen, .respiratoryRate: nil
    }
    let values: [Date: Double] = switch metric {
    case .heartRate, .respiratoryRate:
      dailyMeans(for: metric, from: measurements)
    case .heartRateVariability:
      comparison?.sleepMedians.filter { interval.halfOpenRange.contains($0.key) } ?? [:]
    case .restingHeartRate, .bloodOxygen, .vo2Max:
      measurements.reduce(into: [:]) { values, sample in
        guard queryInterval(for: metric).halfOpenRange.contains(sample.endDate),
              metric.isUsableForProjection(sample.value)
        else {
          return
        }
        let day = calendar.startOfDay(for: sample.endDate)
        if values[day] == nil {
          values[day] = sample.value
        }
      }
    }
    let readings = values.sorted { $0.key < $1.key }.map { DailyHealthValue(day: $0.key, value: $0.value) }
    return HealthTrend(readings: readings, baseline: comparison?.baseline)
  }

  /// Main-sleep intervals are disjoint. Keep the entire first night, including time before the chart starts.
  func sleepDurations(from asleepByWakeDay: [Date: [DateInterval]]) -> [DailyHealthValue] {
    asleepByWakeDay.compactMap { day, intervals -> DailyHealthValue? in
      guard interval.halfOpenRange.contains(day) else {
        return nil
      }
      let seconds = intervals.reduce(0) { $0 + $1.duration }
      guard seconds > 0 else {
        return nil
      }
      return DailyHealthValue(day: day, value: seconds)
    }.sorted { $0.day < $1.day }
  }

  private func trendReading(
    for metric: TodayHealthMetric, from measurements: [HealthMeasurement], asleepByWakeDay: [Date: [DateInterval]]
  ) -> ReadTodayHealth.Result {
    guard let trace = TodayLoadTrace.current else {
      return readToday(metric, from: measurements, asleepByWakeDay: asleepByWakeDay)
    }
    let interval = trace.start(.measurement(metric), .trendReading)
    defer { interval.finish() }
    return TodayLoadTrace.$baselineStep.withValue(.trendBaseline) {
      readToday(metric, from: measurements, asleepByWakeDay: asleepByWakeDay)
    }
  }

  private func dailyMeans(for metric: TodayHealthMetric, from measurements: [HealthMeasurement]) -> [Date: Double] {
    let means = measurements.reduce(into: [Date: MeasurementMean]()) { means, sample in
      guard queryInterval.halfOpenRange.contains(sample.endDate), metric.isUsableForProjection(sample.value)
      else {
        return
      }
      means[calendar.startOfDay(for: sample.endDate), default: MeasurementMean()].add(sample.value)
    }
    return means.compactMapValues(\.value)
  }
}
