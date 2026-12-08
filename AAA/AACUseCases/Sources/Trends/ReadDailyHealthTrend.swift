import AANModels
import Foundation

struct ReadDailyHealthTrend: Sendable {
  struct Result {
    let readings: [DailyHealthValue]
    let baseline: HealthBaselineRange?
  }

  private struct Mean {
    var value = 0.0
    var count = 0

    mutating func add(_ reading: Double) {
      count += 1
      value += (reading - value) / Double(count)
    }
  }

  let interval: DateInterval
  let calendar: Calendar
  let queryInterval: DateInterval
  private let readToday: ReadTodayHealth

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

  /// HealthKit returns measurements newest first, including a stable ordering for equal end dates.
  func callAsFunction(_ metric: TodayHealthMetric, from measurements: [HealthMeasurement]) -> Result {
    let values: [Date: Double] = switch metric {
    case .heartRate:
      dailyHeartRate(from: measurements)
    case .heartRateVariability:
      dailyHeartRateVariability(from: measurements)
    case .restingHeartRate, .bloodOxygen, .respiratoryRate:
      measurements.reduce(into: [:]) { values, sample in
        guard sample.value.isFinite, metric != .restingHeartRate || sample.value > 0 else {
          return
        }
        let day = calendar.startOfDay(for: sample.endDate)
        if values[day] == nil {
          values[day] = sample.value
        }
      }
    }
    let readings = values.sorted { $0.key < $1.key }.map { DailyHealthValue(day: $0.key, value: $0.value) }
    let baseline: HealthBaselineRange? = switch metric {
    case .restingHeartRate, .heartRateVariability: readToday(metric, from: measurements).baseline
    case .heartRate, .bloodOxygen, .respiratoryRate: nil
    }
    return Result(readings: readings, baseline: baseline)
  }

  private func dailyHeartRate(from measurements: [HealthMeasurement]) -> [Date: Double] {
    let means = measurements.reduce(into: [Date: Mean]()) { means, sample in
      guard sample.value.isFinite, sample.value > 0 else {
        return
      }
      means[calendar.startOfDay(for: sample.endDate), default: Mean()].add(sample.value)
    }
    return means.mapValues(\.value)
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
