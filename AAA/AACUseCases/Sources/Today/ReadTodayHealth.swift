import AANModels
import AARFoundation
import Foundation

struct ReadTodayHealth: Sendable {
  struct Result: Sendable {
    let reading: TodayHealthReading
    var baseline: PersonalHealthBaseline?
  }

  let calendar: Calendar
  private let recentInterval: DateInterval
  private let calculateBaseline: CalculateTodayPersonalBaseline

  init?(now: Date, calendar: Calendar) {
    guard let recentStart = HealthHistory.recentReadingStart(at: now, calendar: calendar) else {
      return nil
    }
    let interval = DateInterval(start: recentStart, end: now)
    guard let calculateBaseline = CalculateTodayPersonalBaseline(recentInterval: interval, calendar: calendar) else {
      return nil
    }
    self.calendar = calendar
    recentInterval = interval
    self.calculateBaseline = calculateBaseline
  }

  func queryInterval(for metric: TodayHealthMetric) -> DateInterval {
    switch metric {
    case .restingHeartRate, .heartRateVariability: calculateBaseline.queryInterval
    case .heartRate, .bloodOxygen: recentInterval
    case .respiratoryRate: DateInterval(start: calendar.startOfDay(for: recentInterval.end), end: recentInterval.end)
    }
  }

  /// The stored window supplies a single metric in descending end-date order.
  func callAsFunction(_ metric: TodayHealthMetric, from measurements: [HealthMeasurement]) -> Result {
    switch metric {
    case .heartRate:
      var accumulator = HeartRateSummaryAccumulator(interval: recentInterval)
      for sample in measurements {
        accumulator.add(beatsPerMinute: sample.value, date: sample.endDate)
      }
      return Result(reading: accumulator.summary.map(TodayHealthReading.heartRate) ?? .empty)
    case .respiratoryRate:
      let interval = queryInterval(for: metric)
      var mean = MeasurementMean()
      for sample in measurements where interval.halfOpenRange.contains(sample.endDate)
        && metric.isUsableForProjection(sample.value)
      {
        mean.add(sample.value)
      }
      guard let value = mean.value else {
        return Result(reading: .empty)
      }
      return Result(reading: .respiratoryRateAverage(DailyHealthValue(day: interval.start, value: value)))
    case .bloodOxygen:
      guard let sample = measurements.first(where: {
        metric.isUsableForProjection($0.value) && recentInterval.halfOpenRange.contains($0.endDate)
      }) else {
        return Result(reading: .empty)
      }
      return Result(reading: .bloodOxygen(.init(saturation: sample.value, date: sample.endDate)))
    case .restingHeartRate:
      let readings = measurements.map { $0.sourced(RestingHeartRateSample(beatsPerMinute: $0.value, date: $0.endDate)) }
      let result = calculateBaseline.restingHeartRate(readings)
      return Result(reading: .restingHeartRate(result.latest, assessment: result.assessment), baseline: result.baseline)
    case .heartRateVariability:
      let readings = measurements.map { $0.sourced(HeartRateVariabilitySample(
        sdnnMilliseconds: $0.value,
        date: $0.endDate
      )) }
      let result = calculateBaseline.heartRateVariability(readings)
      return Result(
        reading: .heartRateVariability(result.latest, assessment: result.assessment),
        baseline: result.baseline
      )
    }
  }
}
