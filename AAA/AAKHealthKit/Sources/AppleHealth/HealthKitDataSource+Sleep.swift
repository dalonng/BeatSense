import AANModels
import Foundation
import HealthKit

extension HealthKitDataSource {
  func canPreviewLongevitySleep(
    in interval: DateInterval, calendar: Calendar, since cursor: SleepHistoryCursor
  ) async throws -> Bool {
    try Task.checkCancellation()
    guard cursor.timeZone == calendar.timeZone, interval.duration > 0, interval.duration.isFinite,
          interval.start.timeIntervalSinceReferenceDate.isFinite, interval.end.timeIntervalSinceReferenceDate.isFinite
    else {
      return false
    }
    // The anchor includes the preceding night so the first wake day is complete.
    let window = RecentSleepWindow(history: interval, calendar: calendar, requiredWakeDays: []).query
    do {
      guard let access = try await visibleSleepWindow(in: window, store: availableSession().store),
            cursor.query.window.end > access.visible.start
      else {
        return false
      }
      return MeasurementAnchor.resume(cursor.query, in: window, earliest: access.earliestAuthorized) != nil
    } catch let error as HKError where error.code == .errorNoData {
      try Task.checkCancellation()
      return false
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
