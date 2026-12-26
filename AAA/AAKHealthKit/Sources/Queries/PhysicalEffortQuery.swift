import AANModels
import Foundation
import HealthKit

/// Keep the open-ended HealthKit anchor and the part of any future parent not yet visible at the last cutoff.
struct PhysicalEffortAnchor {
  private struct Archive: Codable {
    let query: Data
    let deferred: DateInterval?
  }

  let query: MeasurementAnchor
  let deferred: DateInterval?

  static func resume(
    _ cursor: HealthMeasurementCursor?, in window: DateInterval, earliest: Date?
  ) -> PhysicalEffortAnchor? {
    guard let cursor else {
      return nil
    }
    do {
      let archive = try PropertyListDecoder().decode(Archive.self, from: cursor.anchor)
      if let deferred = archive.deferred {
        guard deferred.start >= cursor.window.end, deferred.duration > 0,
              deferred.end.timeIntervalSinceReferenceDate.isFinite
        else {
          return nil
        }
      }
      let raw = HealthMeasurementCursor(
        anchor: archive.query,
        predicateStart: cursor.predicateStart,
        window: cursor.window
      )
      guard let query = MeasurementAnchor.resume(raw, in: window, earliest: earliest) else {
        return nil
      }
      return PhysicalEffortAnchor(query: query, deferred: archive.deferred)
    } catch {
      // A damaged effort archive cannot authorize a preview. Rebuild from the current visible window.
      return nil
    }
  }

  func cursor(in window: DateInterval) throws -> HealthMeasurementCursor {
    let raw = try query.cursor(in: window)
    let data = try PropertyListEncoder().encode(Archive(query: raw.anchor, deferred: deferred))
    return HealthMeasurementCursor(anchor: data, predicateStart: query.start, window: window)
  }
}

/// Changes identify local days to replace. Re-reading those days includes unchanged overlapping intensities.
struct PhysicalEffortQuery {
  let visible: DateInterval
  let calendar: Calendar
  let initial: Bool
  private(set) var deferred: DateInterval?
  private var days: Set<Date> = []
  private var hasDeletions = false

  init(visible: DateInterval, calendar: Calendar, previous: PhysicalEffortAnchor?) throws {
    self.visible = visible
    self.calendar = calendar
    initial = previous == nil
    if let pending = previous?.deferred {
      try include(pending)
    }
  }

  var scope: LongevityDailyScope {
    initial || hasDeletions ? .fullWindow : .incremental(days: days)
  }

  var usesPageSamples: Bool {
    initial && !hasDeletions
  }

  mutating func record(_ additions: [HKQuantitySample], deleted: Bool) throws {
    // HKDeletedObject has no interval. Even during initial pagination a later deletion can undo an earlier page.
    hasDeletions = hasDeletions || deleted
    for sample in additions where sample.endDate > visible.end || (!initial && !hasDeletions) {
      guard sample.startDate < sample.endDate else {
        continue
      }
      try include(DateInterval(start: sample.startDate, end: sample.endDate))
    }
  }

  private mutating func include(_ parent: DateInterval) throws {
    // A future parent will not be delivered again. Store only the outstanding bounds, never its MET value.
    if parent.end > visible.end {
      let start = max(visible.end, parent.start)
      deferred = DateInterval(
        start: min(deferred?.start ?? start, start),
        end: max(deferred?.end ?? parent.end, parent.end)
      )
    }
    guard !initial, !hasDeletions, let overlap = parent.intersection(with: visible), overlap.duration > 0 else {
      return
    }
    var start = overlap.start
    while start < overlap.end {
      guard let day = calendar.dateInterval(of: .day, for: start), day.end > start else {
        throw AppleHealthError.queryFailed
      }
      days.insert(day.start)
      start = day.end
    }
  }

  func rereadIntervals() throws -> [DateInterval] {
    if hasDeletions {
      return [visible]
    }
    return try HealthKitDataSource.dailyIntervals(for: days, in: visible, calendar: calendar)
  }
}
