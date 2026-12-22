import AAJServices
import AANModels
import AARFoundation
import Dependencies
import Foundation

struct ReadTodayHealth: Sendable {
  struct Result: Sendable {
    let reading: TodayHealthReading
    var baseline: PersonalHealthBaseline?
    var sleepMedians: [Date: Double] = [:]
    /// The first sample whose expiry would change this card even without an incoming delta.
    var firstExpiringSample: Date?
  }

  struct LocalReading: Sendable {
    let result: Result
    let read: Duration
    let project: Duration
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
    case .vo2Max: calculateBaseline.vo2MaxInterval
    case .restingHeartRate: calculateBaseline.queryInterval
    case .heartRateVariability:
      // Include the evening preceding the oldest of 28 completed wake days.
      DateInterval(
        start: calendar.startOfDay(for: calculateBaseline.queryInterval.start.addingTimeInterval(-1)),
        end: recentInterval.end
      )
    case .heartRate, .bloodOxygen: recentInterval
    case .respiratoryRate: DateInterval(start: calendar.startOfDay(for: recentInterval.end), end: recentInterval.end)
    }
  }

  /// Only the local read needs a repository. Trend projection below also runs inside the sync transaction.
  @concurrent func callAsFunction(
    _ metric: TodayHealthMetric,
    asleepByWakeDay: [Date: [DateInterval]] = [:]
  ) async throws -> LocalReading {
    try Task.checkCancellation()
    @Dependency(\.healthMeasurementRepository) var repository
    let start = ContinuousClock.now
    let samples = try await repository.measurements(for: metric, in: queryInterval(for: metric))
    try Task.checkCancellation()
    let loaded = ContinuousClock.now
    let result = self(metric, from: samples, asleepByWakeDay: asleepByWakeDay)
    let read = start.duration(to: loaded)
    let project = loaded.duration(to: .now)
    TodayLoadTrace.current?.record(.measurement(metric), .read, read)
    TodayLoadTrace.current?.record(.measurement(metric), .project, project)
    return LocalReading(result: result, read: read, project: project)
  }

  /// The stored window supplies a single metric in descending end-date order.
  func callAsFunction(
    _ metric: TodayHealthMetric,
    from measurements: [HealthMeasurement],
    asleepByWakeDay: [Date: [DateInterval]] = [:]
  ) -> Result {
    switch metric {
    case .heartRate:
      var accumulator = HeartRateSummaryAccumulator(interval: recentInterval)
      for sample in measurements {
        accumulator.add(beatsPerMinute: sample.value, date: sample.endDate)
      }
      return Result(
        reading: accumulator.summary.map(TodayHealthReading.heartRate) ?? .empty,
        firstExpiringSample: accumulator.earliest
      )
    case .respiratoryRate:
      return respiratoryRate(from: measurements)
    case .vo2Max:
      return vo2Max(from: measurements)
    case .bloodOxygen:
      guard let sample = measurements.first(where: {
        metric.isUsableForProjection($0.value) && recentInterval.halfOpenRange.contains($0.endDate)
      }) else {
        return Result(reading: .empty)
      }
      return Result(
        reading: .bloodOxygen(.init(saturation: sample.value, date: sample.endDate)),
        firstExpiringSample: sample.endDate
      )
    case .restingHeartRate:
      let result = restingHeartRate(from: measurements)
      return Result(
        reading: .restingHeartRate(result.latest, assessment: result.assessment),
        baseline: result.baseline, firstExpiringSample: result.latest?.date
      )
    case .heartRateVariability:
      let readings = measurements.map { $0.sourced(HeartRateVariabilitySample(
        sdnnMilliseconds: $0.value,
        date: $0.endDate
      )) }
      let interval = TodayLoadTrace.current?.start(.measurement(metric), TodayLoadTrace.baselineStep)
      defer { interval?.finish() }
      let result = calculateBaseline.heartRateVariability(readings, asleepByWakeDay: asleepByWakeDay)
      return Result(
        reading: .heartRateVariability(result.latest, assessment: result.assessment),
        baseline: result.baseline, sleepMedians: result.dailyValues, firstExpiringSample: result.latest?.date
      )
    }
  }

  func restingHeartRate(
    from measurements: [HealthMeasurement]
  ) -> CalculateTodayPersonalBaseline.Reading<RestingHeartRateSample> {
    let readings = measurements.map { $0.sourced(RestingHeartRateSample(beatsPerMinute: $0.value, date: $0.endDate)) }
    let interval = TodayLoadTrace.current?.start(.measurement(.restingHeartRate), TodayLoadTrace.baselineStep)
    defer { interval?.finish() }
    return calculateBaseline.restingHeartRate(readings)
  }

  private func vo2Max(from measurements: [HealthMeasurement]) -> Result {
    let readings = measurements.map { $0.sourced(VO2MaxSample(
      millilitersPerKilogramPerMinute: $0.value, date: $0.endDate
    )) }
    let interval = TodayLoadTrace.current?.start(.measurement(.vo2Max), TodayLoadTrace.baselineStep)
    defer { interval?.finish() }
    let result = calculateBaseline.vo2Max(readings)
    guard let latest = result.latest else {
      return Result(reading: .empty)
    }
    // This window only expires at local midnight, when the refresh plan invalidates all cards.
    return Result(reading: .vo2Max(latest, assessment: result.assessment), baseline: result.baseline)
  }

  private func respiratoryRate(
    from measurements: [HealthMeasurement],
    asleepByWakeDay _: [Date: [DateInterval]] = [:]
  ) -> Result {
    let interval = queryInterval(for: .respiratoryRate)
    var mean = MeasurementMean()
    for sample in measurements where interval.halfOpenRange.contains(sample.endDate)
      && TodayHealthMetric.respiratoryRate.isUsableForProjection(sample.value)
    {
      mean.add(sample.value)
    }
    guard let value = mean.value else {
      return Result(reading: .empty)
    }
    return Result(reading: .respiratoryRateAverage(DailyHealthValue(day: interval.start, value: value)))
  }
}
