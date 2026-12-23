import AANModels
import Foundation
import SwiftData

/// A page and its anchor are saved together. Only the last page replaces the visible history.
enum MeasurementImport {
  private typealias Page = HealthDataSchemaV6.MeasurementPage

  static func cursor(for metric: TodayHealthMetric, in context: ModelContext) throws -> HealthMeasurementCursor? {
    guard let row = try lastPage(for: metric, in: context) else {
      return nil
    }
    guard row.windowStart < row.windowEnd, !row.anchor.isEmpty else {
      throw HealthMeasurementStore.StoreError.invalidCursor
    }
    return HealthMeasurementCursor(
      anchor: row.anchor,
      predicateStart: row.predicateStart,
      window: DateInterval(start: row.windowStart, end: row.windowEnd)
    )
  }

  static func stage(
    _ changes: HealthMeasurementChanges, in window: MeasurementWindow, context: ModelContext
  ) throws {
    guard let cursor = changes.cursor else {
      throw HealthMeasurementStore.StoreError.invalidCursor
    }
    let position: Int
    if case .fullWindow = changes.scope {
      try discard(for: window.metric, in: context)
      position = 0
    } else {
      let last = try lastPage(for: window.metric, in: context)
      guard last?.anchor != cursor.anchor else {
        throw HealthMeasurementStore.StoreError.invalidCursor
      }
      position = (last?.position ?? -1) + 1
    }
    for measurement in changes.measurements {
      try window.validate(measurement)
    }
    let data = try PropertyListEncoder().encode(Batch(changes))
    context.insert(Page(metric: window.metric, position: position, cursor: cursor, payload: data))
    try Task.checkCancellation()
  }

  /// Replaying a later page supersedes a previous series, including a deletion with no replacement.
  static func finish(
    _ changes: HealthMeasurementChanges, in window: MeasurementWindow, context: ModelContext,
    trace: MeasurementSyncTrace? = nil
  ) throws -> HealthMeasurementChanges {
    let pages = try context.fetch(descriptor(for: window.metric))
    guard !pages.isEmpty else {
      return changes
    }
    guard case let .incremental(finalIDs) = changes.scope else {
      for page in pages {
        context.delete(page)
      }
      return changes
    }
    var full = false
    var replaced: Set<UUID> = []
    var entries: [UUID: [HealthMeasurement]] = [:]
    for (index, page) in pages.enumerated() {
      try Task.checkCancellation()
      guard page.position == index, page.windowStart <= window.interval.start, page.windowEnd <= window.interval.end,
            page.predicateStart == changes.cursor?.predicateStart
      else {
        throw HealthMeasurementStore.StoreError.invalidCursor
      }
      let decoding = trace?.now()
      let batch = try PropertyListDecoder().decode(Batch.self, from: page.payload)
      trace?.finish(.decode, since: decoding)
      if let ids = batch.replaced {
        for id in ids {
          entries[id] = nil
        }
        replaced.formUnion(ids)
      } else {
        full = true
      }
      for item in batch.readings where item.end >= window.interval.start {
        entries[item.uuid, default: []].append(item.measurement(for: window.metric))
      }
      context.delete(page)
    }
    for id in finalIDs {
      entries[id] = nil
    }
    replaced.formUnion(finalIDs)
    return HealthMeasurementChanges(
      scope: full ? .fullWindow : .incremental(replacedParents: replaced),
      measurements: entries.values.flatMap(\.self) + changes.measurements, cursor: changes.cursor
    )
  }

  private static func descriptor(for metric: TodayHealthMetric) -> FetchDescriptor<Page> {
    let key = metric.rawValue
    return FetchDescriptor(predicate: #Predicate { $0.metric == key }, sortBy: [SortDescriptor(\.position)])
  }

  private static func lastPage(for metric: TodayHealthMetric, in context: ModelContext) throws -> Page? {
    var fetch = descriptor(for: metric)
    fetch.sortBy = [SortDescriptor(\.position, order: .reverse)]
    fetch.fetchLimit = 1
    return try context.fetch(fetch).first
  }

  static func discard(for metric: TodayHealthMetric, in context: ModelContext) throws {
    for page in try context.fetch(descriptor(for: metric)) {
      context.delete(page)
    }
  }

  private struct Batch: Codable {
    let replaced: Set<UUID>?
    let readings: [Reading]

    init(_ changes: HealthMeasurementChanges) {
      switch changes.scope {
      case .fullWindow: replaced = nil
      case let .incremental(ids): replaced = ids
      }
      readings = changes.measurements.map(Reading.init)
    }
  }

  /// This temporary representation is private to the import. It need not change with the published table.
  private struct Reading: Codable {
    let uuid: UUID
    let ordinal: Int
    let start: Date
    let end: Date
    let value: Double
    let source: String
    let device: String?

    init(_ sample: HealthMeasurement) {
      uuid = sample.healthKitUUID
      ordinal = sample.ordinal
      start = sample.startDate
      end = sample.endDate
      value = sample.value
      source = sample.sourceIdentifier
      device = sample.deviceIdentifier
    }

    func measurement(for metric: TodayHealthMetric) -> HealthMeasurement {
      HealthMeasurement(
        metric: metric,
        healthKitUUID: uuid,
        ordinal: ordinal,
        startDate: start,
        endDate: end,
        value: value,
        sourceIdentifier: source,
        deviceIdentifier: device
      )
    }
  }
}
