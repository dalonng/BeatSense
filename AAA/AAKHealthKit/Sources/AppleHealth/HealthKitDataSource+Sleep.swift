import AANModels
import Foundation
import HealthKit

extension HealthKitDataSource {
  func mainSleeps(in interval: DateInterval, calendar: Calendar) async throws -> [SleepSummary] {
    try Task.checkCancellation()
    guard interval.start.timeIntervalSinceReferenceDate.isFinite, interval.end.timeIntervalSinceReferenceDate.isFinite,
          interval.duration.isFinite, interval.duration > 0
    else {
      throw AppleHealthError.queryFailed
    }
    let store = try availableSession().store
    // Include the preceding local night, but never extend a limited read grant.
    let history = RecentSleepWindow(history: interval, calendar: calendar, requiredWakeDays: [])
    do {
      guard let window = try await queryWindow(for: HealthKitTypes.sleepAnalysis, in: history.query, store: store)
      else {
        return []
      }
      let samples = try await SleepSampleQuery(in: window.visible).result(for: store)
      try Task.checkCancellation()
      let nights = MainSleepSession.sessions(
        from: samples, in: window.visible, wakingSince: interval.start, calendar: calendar
      )
      try Task.checkCancellation()
      return nights.compactMap { $0.summary.endDate < interval.end ? $0.summary : nil }
    } catch let error as HKError where error.code == .errorNoData {
      try Task.checkCancellation()
      return []
    } catch {
      throw Self.serviceError(for: error, fallback: .queryFailed)
    }
  }

  func sleepSamples(in interval: DateInterval) async throws -> [SleepSample] {
    guard !Task.isCancelled else {
      throw CancellationError()
    }
    do {
      let query = try SleepSampleQuery(in: interval)
      return try await query.result(for: availableSession().store)
    } catch let error as AppleHealthError {
      throw error
    } catch {
      throw Self.serviceError(for: error, fallback: .queryFailed)
    }
  }
}
