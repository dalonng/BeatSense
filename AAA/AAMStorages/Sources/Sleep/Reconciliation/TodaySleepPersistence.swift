import AANModels
import Foundation
import SwiftData

enum TodaySleepPersistence {
  private typealias Row = HealthDataSchemaV7.TodaySleep

  static func reconcile(
    _ batches: [SleepSummaryBatch], today: Date, timeZone: TimeZone, in context: ModelContext
  ) throws {
    let day = try SleepSummaryValidation.wakeDay(containing: today, timeZone: timeZone)
    let batch = batches.last { $0.contains(day) }
    if let session = batch?.session {
      guard try SleepSummaryValidation.wakeDay(containing: session.summary.endDate, timeZone: timeZone) == day else {
        throw SleepSummaryStore.StoreError.invalidWakeDate
      }
      let stages = try PropertyListEncoder().encode(session.stages.map(Stage.init))
      context.insert(Row(wakeDay: day, timeZone: timeZone, stages: stages))
      return
    }

    // An unrelated delta retains the active session. A deletion, day rollover or time zone change clears it.
    if let row = try context.fetch(FetchDescriptor<Row>()).first,
       batch != nil || row.wakeDay != day || row.timeZoneIdentifier != timeZone.identifier
    {
      context.delete(row)
    }
  }

  /// A standalone summary replacement cannot establish that the previous chart is still valid.
  static func discard(in context: ModelContext, ifAffected includes: (String) -> Bool) throws {
    if let row = try context.fetch(FetchDescriptor<Row>()).first, includes(row.wakeDay) {
      context.delete(row)
    }
  }

  static func read(
    day: String, timeZone: TimeZone, summary: SleepSummary, in context: ModelContext
  ) throws -> SleepSession? {
    guard let row = try context.fetch(FetchDescriptor<Row>()).first,
          row.wakeDay == day, row.timeZoneIdentifier == timeZone.identifier
    else {
      return nil
    }
    let stages = try PropertyListDecoder().decode([Stage].self, from: row.stages)
    guard let session = try SleepSession(stages: stages.map { try $0.sample() }), session.summary == summary else {
      return nil
    }
    return session
  }

  /// Persist the resolved sequence, with explicit stage names independent of the domain enum's representation.
  private struct Stage: Codable {
    let start: Date
    let duration: TimeInterval
    let state: String

    init(_ sample: SleepSample) {
      start = sample.interval.start
      duration = sample.interval.duration
      state = switch sample.state {
      case .awake: "awake"
      case .asleep: "asleep"
      case .rem: "rem"
      case .core: "core"
      case .deep: "deep"
      }
    }

    func sample() throws -> SleepSample {
      guard start.timeIntervalSinceReferenceDate.isFinite, duration.isFinite, duration > 0 else {
        throw SleepSummaryStore.StoreError.invalidSummary
      }
      let value: SleepSample.State = switch state {
      case "awake": .awake
      case "asleep": .asleep
      case "rem": .rem
      case "core": .core
      case "deep": .deep
      default: throw SleepSummaryStore.StoreError.invalidSummary
      }
      return SleepSample(interval: DateInterval(start: start, duration: duration), state: value)
    }
  }
}
