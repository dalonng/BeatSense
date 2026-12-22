import AAJServices
import AANModels
import AARFoundation
import Dependencies
import Foundation

public struct ReadHealthStorageOverview: Sendable {
  public struct RestingHeartRateCoverage: Sendable {
    public let window: PersonalHealthBaseline.Window
    public let readingDays: Int
    public let sourceDays: Int
    public let modelDays: Int
  }

  public struct Snapshot: Sendable {
    public let measurements: [MeasurementStorageSummary]
    public let sleep: SleepStorageSummary
    public let restingHeartRate: [RestingHeartRateCoverage]
    public let readAt: Date

    public var measurementCount: Int {
      measurements.reduce(0) { $0 + $1.records.count }
    }

    public var stagedPageCount: Int {
      measurements.reduce(0) { $0 + $1.stagedPageCount }
    }
  }

  @Dependency(\.healthMeasurementRepository) private var measurements
  @Dependency(\.sleepSummaryRepository) private var sleep

  public init() {}

  @concurrent public func callAsFunction() async throws -> Snapshot {
    try Task.checkCancellation()
    let now = Date.now
    async let metrics = measurements.storageSummaries()
    async let summaries = sleep.storageSummary()
    async let coverage = restingHeartRateCoverage(at: now)
    let (measurementRows, sleepRows, resting) = try await (metrics, summaries, coverage)
    try Task.checkCancellation()
    return Snapshot(measurements: measurementRows, sleep: sleepRows, restingHeartRate: resting, readAt: now)
  }

  private func restingHeartRateCoverage(at now: Date) async throws -> [RestingHeartRateCoverage] {
    guard let today = ReadTodayHealth(now: now, calendar: .current) else {
      return []
    }
    let readings = try await measurements.measurements(
      for: .restingHeartRate, in: today.queryInterval(for: .restingHeartRate)
    )
    try Task.checkCancellation()
    return Self.coverage(for: readings, today: today)
  }

  static func coverage(for measurements: [HealthMeasurement], today: ReadTodayHealth) -> [RestingHeartRateCoverage] {
    let interval = today.queryInterval(for: .restingHeartRate)
    let calendar = today.calendar
    let readings = measurements.filter {
      $0.metric == .restingHeartRate && interval.halfOpenRange.contains($0.endDate)
        && $0.metric.isValidMeasurementValue($0.value)
    }
    // No verified window and an empty window both yield no readings. Neither proves the user denied access.
    guard let latest = readings.max(by: { $0.endDate < $1.endDate }) else {
      return []
    }
    let days = Set(readings.map { calendar.startOfDay(for: $0.endDate) })
    let sameSource = Set(readings.compactMap {
      $0.sourceIdentifier == latest.sourceIdentifier ? calendar.startOfDay(for: $0.endDate) : nil
    })
    let matching = today.restingHeartRate(from: readings).dailyValues.keys

    return PersonalHealthBaseline.Window.adaptive.reversed().compactMap { window in
      guard let history = window.history(before: interval.end, calendar: calendar) else {
        return nil
      }
      let range = history.halfOpenRange
      return RestingHeartRateCoverage(
        window: window, readingDays: days.count(where: range.contains),
        sourceDays: sameSource.count(where: range.contains), modelDays: matching.count(where: range.contains)
      )
    }
  }
}
