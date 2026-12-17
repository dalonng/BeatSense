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
          let firstDate = calendar.date(byAdding: .day, value: -29, to: today.start),
          let readToday = ReadTodayHealth(now: now, calendar: calendar)
    else {
      return nil
    }
    let firstDay = calendar.startOfDay(for: firstDate)
    interval = DateInterval(start: firstDay, end: today.end)
    queryInterval = DateInterval(start: firstDay, end: now)
    self.readToday = readToday
    self.calendar = calendar
  }

  /// The merged window supplies measurements newest first, including a stable ordering for equal end dates.
  func callAsFunction(_ metric: TodayHealthMetric, from measurements: [HealthMeasurement]) -> HealthTrend {
    #if AABDEVELOP
      let start = ContinuousClock.now
      defer { TodayLoadTrace.current?.record(.measurement(metric), .dailyTrend, start.duration(to: .now)) }
    #endif
    let values: [Date: Double] = switch metric {
    case .heartRate, .respiratoryRate:
      dailyMeans(for: metric, from: measurements)
    case .heartRateVariability:
      dailyHeartRateVariability(from: measurements)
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
    let baseline: PersonalHealthBaseline? = switch metric {
    case .restingHeartRate, .heartRateVariability: trendBaseline(for: metric, from: measurements)
    case .heartRate, .bloodOxygen, .respiratoryRate: nil
    }
    return HealthTrend(readings: readings, baseline: baseline)
  }

  private func trendBaseline(
    for metric: TodayHealthMetric, from measurements: [HealthMeasurement]
  ) -> PersonalHealthBaseline? {
    #if AABDEVELOP
      let start = ContinuousClock.now
      defer { TodayLoadTrace.current?.record(.measurement(metric), .trendReading, start.duration(to: .now)) }
      return TodayLoadTrace.$baselineStep.withValue(.trendBaseline) {
        readToday(metric, from: measurements).baseline
      }
    #else
      return readToday(metric, from: measurements).baseline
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

  private func dailyHeartRateVariability(from measurements: [HealthMeasurement]) -> [Date: Double] {
    let aggregation = AggregateComparableHealthReadings<HeartRateVariabilitySample>(
      value: \.sdnnMilliseconds, date: \.date, method: .medianInComparablePeriod, calendar: calendar
    )
    let days = measurements.reduce(into: [Date: [SourcedHealthSample<HeartRateVariabilitySample>]]()) { days, sample in
      let reading = sample.sourced(HeartRateVariabilitySample(sdnnMilliseconds: sample.value, date: sample.endDate))
      days[calendar.startOfDay(for: sample.endDate), default: []].append(reading)
    }
    return days.compactMapValues { readings in
      let usable = readings.filter(aggregation.isUsable)
      guard let latest = usable.first else {
        return nil
      }
      let reference = aggregation.reference(for: latest)
      return aggregation.dailyValue(in: usable.filter { aggregation.isComparable($0, to: reference) })
    }
  }
}
