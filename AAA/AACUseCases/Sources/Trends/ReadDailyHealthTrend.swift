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

  /// The merged window supplies measurements newest first, including a stable ordering for equal end dates.
  func callAsFunction(
    _ metric: TodayHealthMetric,
    from measurements: [HealthMeasurement],
    asleepByWakeDay: [Date: [DateInterval]] = [:]
  ) -> HealthTrend {
    #if AABDEVELOP
      let start = ContinuousClock.now
      defer { TodayLoadTrace.current?.record(.measurement(metric), .dailyTrend, start.duration(to: .now)) }
    #endif
    let comparison: ReadTodayHealth.Result? = switch metric {
    case .restingHeartRate, .heartRateVariability:
      trendReading(for: metric, from: measurements, asleepByWakeDay: asleepByWakeDay)
    case .heartRate, .bloodOxygen, .respiratoryRate: nil
    }
    let values: [Date: Double] = switch metric {
    case .heartRate, .respiratoryRate:
      dailyMeans(for: metric, from: measurements)
    case .heartRateVariability:
      comparison?.sleepMedians.filter { interval.halfOpenRange.contains($0.key) } ?? [:]
    case .restingHeartRate, .bloodOxygen:
      measurements.reduce(into: [:]) { values, sample in
        guard metric.isUsableForProjection(sample.value) else {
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

  private func trendReading(
    for metric: TodayHealthMetric, from measurements: [HealthMeasurement], asleepByWakeDay: [Date: [DateInterval]]
  ) -> ReadTodayHealth.Result {
    #if AABDEVELOP
      let start = ContinuousClock.now
      defer { TodayLoadTrace.current?.record(.measurement(metric), .trendReading, start.duration(to: .now)) }
      return TodayLoadTrace.$baselineStep.withValue(.trendBaseline) {
        readToday(metric, from: measurements, asleepByWakeDay: asleepByWakeDay)
      }
    #else
      return readToday(metric, from: measurements, asleepByWakeDay: asleepByWakeDay)
    #endif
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
