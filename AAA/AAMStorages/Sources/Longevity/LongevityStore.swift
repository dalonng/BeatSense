import AANModels
import AARFoundation
import Foundation

/// Eviction discards a single projection and its anchor together. Other metrics can resume independently.
public actor LongevityStore {
  public static let shared = LongevityStore(directory: .cachesDirectory)

  enum StoreError: Error {
    case invalidCache
  }

  private let directory: URL
  private var sleepFile: URL {
    directory.appending(path: "Longevity/Sleep.plist")
  }

  init(directory: URL) {
    self.directory = directory
  }

  public func readDaily(for metric: LongevityDailyMetric) throws -> LongevityDailyCache? {
    try read(from: file(for: metric)) { (stored: Stored<Double>) in
      try stored.validate(for: metric)
      return LongevityDailyCache(
        daily: stored.daily, cursor: stored.query, calendarIdentifier: stored.calendarIdentifier,
        timeZoneIdentifier: stored.timeZoneIdentifier
      )
    }
  }

  public func replaceDaily(_ cache: LongevityDailyCache?, for metric: LongevityDailyMetric) throws {
    let stored = cache.map {
      Stored(
        daily: $0.daily,
        query: $0.cursor,
        calendarIdentifier: $0.calendarIdentifier,
        timeZoneIdentifier: $0.timeZoneIdentifier
      )
    }
    try stored?.validate(for: metric)
    try replace(stored, at: file(for: metric))
  }

  public func readSleep() throws -> LongevitySleepCache? {
    try read(from: sleepFile) { (stored: Stored<SleepDay>) in
      let cursor = try stored.sleepCursor()
      return LongevitySleepCache(
        daily: stored.daily.mapValues { LongevitySleepDay(duration: $0.duration, midpoint: $0.midpoint) },
        cursor: cursor, calendarIdentifier: stored.calendarIdentifier
      )
    }
  }

  public func replaceSleep(_ cache: LongevitySleepCache?) throws {
    let stored = cache.map {
      Stored(
        daily: $0.daily.mapValues { SleepDay(duration: $0.duration, midpoint: $0.midpoint) },
        query: $0.cursor.query, calendarIdentifier: $0.calendarIdentifier,
        timeZoneIdentifier: $0.cursor.timeZone.identifier, sampleDays: $0.cursor.sampleDays
      )
    }
    _ = try stored?.sleepCursor()
    try replace(stored, at: sleepFile)
  }

  private func file(for metric: LongevityDailyMetric) -> URL {
    switch metric {
    case .heartPoints: directory.appending(path: "HeartPoints/HeartPoints.plist")
    case .restingHeartRate: directory.appending(path: "Longevity/RestingHeartRate.plist")
    case .vo2Max: directory.appending(path: "Longevity/VO2Max.plist")
    }
  }

  private func read<Day: Codable, Cache>(
    from file: URL, restore: (Stored<Day>) throws -> Cache
  ) throws -> Cache? {
    try Task.checkCancellation()
    let data: Data
    do {
      data = try Data(contentsOf: file)
    } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
      return nil
    }

    do {
      return try restore(PropertyListDecoder().decode(Stored<Day>.self, from: data))
    } catch {
      // Only discard invalid contents. File protection and other I/O failures must leave the cache intact.
      AppLogging.logger(category: "Longevity").warning("Discarding an unreadable or outdated longevity cache.")
      try clear(file)
      return nil
    }
  }

  private func replace(_ stored: Stored<some Codable>?, at file: URL) throws {
    try Task.checkCancellation()
    guard let stored else {
      try clear(file)
      return
    }
    let encoder = PropertyListEncoder()
    encoder.outputFormat = .binary
    let data = try encoder.encode(stored)

    var directory = file.deletingLastPathComponent()
    try FileManager.default.createDirectory(
      at: directory, withIntermediateDirectories: true, attributes: [.protectionKey: FileProtectionType.complete]
    )
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try directory.setResourceValues(values)
    try Task.checkCancellation()
    try data.write(to: file, options: [.atomic, .completeFileProtection])
  }

  private func clear(_ file: URL) throws {
    do {
      try FileManager.default.removeItem(at: file)
    } catch let error as CocoaError where error.code == .fileNoSuchFile {
      // The system may already have purged the file.
    }
  }

  private struct SleepDay: Codable {
    let duration: TimeInterval
    let midpoint: TimeInterval
  }

  /// Keep the flat v1 Heart Points fields. Only sleep adds a UUID-to-local-day index for deletions.
  private struct Stored<Day: Codable>: Codable {
    private static var currentVersion: Int {
      1
    }

    let version: Int
    let daily: [Date: Day]
    let anchor: Data
    let predicateStart: Date
    let windowStart: Date
    let windowEnd: Date
    let calendarIdentifier: String
    let timeZoneIdentifier: String
    let sampleDays: [UUID: Date]?

    init(
      daily: [Date: Day], query: HealthMeasurementCursor, calendarIdentifier: String,
      timeZoneIdentifier: String, sampleDays: [UUID: Date]? = nil
    ) {
      version = Self.currentVersion
      self.daily = daily
      anchor = query.anchor
      predicateStart = query.predicateStart
      windowStart = query.window.start
      windowEnd = query.window.end
      self.calendarIdentifier = calendarIdentifier
      self.timeZoneIdentifier = timeZoneIdentifier
      self.sampleDays = sampleDays
    }

    var query: HealthMeasurementCursor {
      let window = DateInterval(start: windowStart, end: windowEnd)
      return HealthMeasurementCursor(anchor: anchor, predicateStart: predicateStart, window: window)
    }

    private func validatedTimeZone() throws -> TimeZone {
      guard version == Self.currentVersion, !anchor.isEmpty, !calendarIdentifier.isEmpty,
            let timeZone = TimeZone(identifier: timeZoneIdentifier),
            predicateStart.timeIntervalSinceReferenceDate.isFinite,
            predicateStart < windowEnd, windowStart < windowEnd, windowEnd.timeIntervalSince(windowStart).isFinite
      else {
        throw StoreError.invalidCache
      }
      return timeZone
    }

    func validate(for metric: LongevityDailyMetric) throws where Day == Double {
      _ = try validatedTimeZone()
      guard sampleDays == nil, daily.allSatisfy({ day, value in
        guard day >= windowStart, day < windowEnd else {
          return false
        }
        switch metric {
        case .heartPoints: return value.isFinite && value >= 0
        case .restingHeartRate: return TodayHealthMetric.restingHeartRate.isValidMeasurementValue(value)
        case .vo2Max: return TodayHealthMetric.vo2Max.isValidMeasurementValue(value)
        }
      }) else {
        throw StoreError.invalidCache
      }
    }

    func sleepCursor() throws -> SleepHistoryCursor where Day == SleepDay {
      let timeZone = try validatedTimeZone()
      // The query includes the preceding night. A future sample defers the cursor while newer
      // wake days can already be reconciled, so only the deletion index is bounded by its end.
      guard let sampleDays, sampleDays.values.allSatisfy({ $0 >= windowStart && $0 <= windowEnd }),
            daily.allSatisfy({ day, night in
              day.timeIntervalSinceReferenceDate.isFinite && day >= windowStart
                && night.duration.isFinite && night.duration > 0 && (0 ..< 86400).contains(night.midpoint)
            })
      else {
        throw StoreError.invalidCache
      }
      return SleepHistoryCursor(query: query, timeZone: timeZone, sampleDays: sampleDays)
    }
  }
}
