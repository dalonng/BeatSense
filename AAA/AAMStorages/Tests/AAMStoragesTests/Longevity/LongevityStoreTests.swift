@testable import AAMStorages
import AANModels
import Foundation
import Testing

struct LongevityStoreTests {
  private let directory = TemporaryStoreDirectory()
  private let start = Date(timeIntervalSinceReferenceDate: 0)
  private var store: LongevityStore {
    LongevityStore(directory: directory.url)
  }

  private var heartPointsFile: URL {
    directory.url.appending(path: "HeartPoints/HeartPoints.plist")
  }

  private func cache(_ daily: [Date: Double], anchor: Data = Data([1])) -> LongevityDailyCache {
    let window = DateInterval(start: start, duration: 3 * 86400)
    return LongevityDailyCache(
      daily: daily,
      cursor: .init(anchor: anchor, predicateStart: start - 86400, window: window),
      calendarIdentifier: String(describing: Calendar.Identifier.gregorian),
      timeZoneIdentifier: TimeZone.gmt.identifier
    )
  }

  private func sleepCache(
    duration: TimeInterval = 28800, midpoint: TimeInterval = 0, sampleDays: [UUID: Date] = [:]
  ) -> LongevitySleepCache {
    let window = DateInterval(start: start - 86400, end: start + 3600)
    let cursor = SleepHistoryCursor(
      query: .init(anchor: Data([7]), predicateStart: window.start, window: window),
      timeZone: .gmt, sampleDays: sampleDays
    )
    // Future samples can delay the anchor while the next wake day is already available.
    return LongevitySleepCache(
      daily: [start + 86400: .init(duration: duration, midpoint: midpoint)],
      cursor: cursor, calendarIdentifier: String(describing: Calendar.Identifier.gregorian)
    )
  }

  @Test func `the v1 Heart Points file restores sparse totals and the matching anchor`() async throws {
    #expect(try await store.readDaily(for: .heartPoints) == nil)
    let initial = cache([start: 0, start + 2 * 86400: 12.75])
    try await store.replaceDaily(initial, for: .heartPoints)
    let folder = heartPointsFile.deletingLastPathComponent()
    let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
    #expect(files.count == 1)
    let data = try Data(contentsOf: heartPointsFile)
    #expect(data.starts(with: "bplist00".utf8))
    let plist = try #require(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
    #expect(plist["version"] as? Int == 1)
    let fields = Set([
      "version", "daily", "anchor", "predicateStart", "windowStart", "windowEnd", "calendarIdentifier",
      "timeZoneIdentifier",
    ])
    #expect(Set(plist.keys) == fields)
    #expect(try folder.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
    #expect(try await store.readDaily(for: .heartPoints) == initial)

    let empty = cache([:], anchor: Data([2]))
    try await store.replaceDaily(empty, for: .heartPoints)
    #expect(try await store.readDaily(for: .heartPoints) == empty)
    try await store.replaceDaily(nil, for: .heartPoints)
    try await store.replaceDaily(nil, for: .heartPoints)
    #expect(!FileManager.default.fileExists(atPath: heartPointsFile.path))
    #expect(try await store.readDaily(for: .heartPoints) == nil)
  }

  @Test func `daily metrics use independent files and accept zero only for Heart Points`() async throws {
    let points = cache([start: 0])
    let resting = cache([start: 55], anchor: Data([2]))
    let fitness = cache([start: 42.5], anchor: Data([3]))
    try await store.replaceDaily(points, for: .heartPoints)
    try await store.replaceDaily(resting, for: .restingHeartRate)
    try await store.replaceDaily(fitness, for: .vo2Max)
    for metric in [LongevityDailyMetric.restingHeartRate, .vo2Max] {
      await #expect(throws: LongevityStore.StoreError.invalidCache) {
        try await store.replaceDaily(points, for: metric)
      }
    }
    #expect(try await store.readDaily(for: .restingHeartRate) == resting)
    try await store.replaceDaily(nil, for: .restingHeartRate)
    #expect(try await store.readDaily(for: .restingHeartRate) == nil)
    #expect(try await store.readDaily(for: .vo2Max) == fitness)
    #expect(try await store.readDaily(for: .heartPoints) == points)
  }

  @Test func `invalid days points or anchors never replace the previous checkpoint`() async throws {
    let valid = cache([start: 75])
    try await store.replaceDaily(valid, for: .heartPoints)
    let invalid = [
      cache([start - 86400: 1]), cache([valid.cursor.window.end: 1]),
      cache([start: -1]), cache([start: .infinity]), cache([start: .nan]),
      cache([start: 1], anchor: Data()),
    ]
    for item in invalid {
      await #expect(throws: LongevityStore.StoreError.invalidCache) {
        try await store.replaceDaily(item, for: .heartPoints)
      }
    }
    #expect(try await store.readDaily(for: .heartPoints) == valid)
  }

  @Test func `corrupt or incompatible files invalidate the entire checkpoint and can be rebuilt`() async throws {
    let initial = cache([start: 0])
    try await store.replaceDaily(initial, for: .heartPoints)
    var plist = try #require(PropertyListSerialization.propertyList(
      from: Data(contentsOf: heartPointsFile), format: nil
    ) as? [String: Any])
    plist["version"] = 99
    let unsupported = try PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0)
    for data in [Data([0xFF]), unsupported] {
      try data.write(to: heartPointsFile)
      #expect(try await store.readDaily(for: .heartPoints) == nil)
      #expect(!FileManager.default.fileExists(atPath: heartPointsFile.path))
      try await store.replaceDaily(initial, for: .heartPoints)
      #expect(try await store.readDaily(for: .heartPoints) == initial)
    }
  }

  @Test func `sleep restores newer wake days with the deferred query and preceding night deletion index`() async throws {
    #expect(try await store.readSleep() == nil)
    let valid = sleepCache(sampleDays: [UUID(): start - 86400, UUID(): start])
    try await store.replaceSleep(valid)
    #expect(try await store.readSleep() == valid)
    let invalid = [
      sleepCache(duration: 0), sleepCache(duration: .infinity), sleepCache(midpoint: -1),
      sleepCache(midpoint: 86400), sleepCache(midpoint: .nan), sleepCache(sampleDays: [UUID(): start - 2 * 86400]),
    ]
    for item in invalid {
      await #expect(throws: LongevityStore.StoreError.invalidCache) { try await store.replaceSleep(item) }
    }
    #expect(try await store.readSleep() == valid)
    try await store.replaceSleep(nil)
    #expect(try await store.readSleep() == nil)
  }

  @Test func `losing the deletion index invalidates only sleep`() async throws {
    let resting = cache([start: 56])
    try await store.replaceDaily(resting, for: .restingHeartRate)
    let sleep = sleepCache()
    try await store.replaceSleep(sleep)
    #expect(try await store.readSleep() == sleep)
    let file = directory.url.appending(path: "Longevity/Sleep.plist")
    let folder = file.deletingLastPathComponent()
    #expect(try folder.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
    var plist = try #require(PropertyListSerialization.propertyList(
      from: Data(contentsOf: file), format: nil
    ) as? [String: Any])
    plist["sampleDays"] = nil
    try PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0).write(to: file)
    #expect(try await store.readSleep() == nil)
    #expect(!FileManager.default.fileExists(atPath: file.path))
    #expect(try await store.readDaily(for: .restingHeartRate) == resting)
  }
}
