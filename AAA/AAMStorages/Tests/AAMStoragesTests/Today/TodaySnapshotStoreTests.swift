@testable import AAMStorages
import AANModels
import CryptoKit
import Foundation
import Testing

struct TodaySnapshotStoreTests {
  private let directory = TemporaryStoreDirectory()
  private let name = "test.today." + UUID().uuidString

  private var store: TodaySnapshotStore {
    TodaySnapshotStore(name: name, directory: directory.url)
  }

  private var keyURL: URL {
    directory.url.appending(path: name + ".key")
  }

  private var preview: TodayHealthSnapshot {
    TodayHealthSnapshot(readings: [.heartRate: .empty], sleep: nil)
  }

  private var previewWithSleepHeartRate: TodayHealthSnapshot {
    TodayHealthSnapshot(
      readings: preview.readings, sleep: nil, sleepHeartRate: .init(todayValue: 54, status: .building, window: nil)
    )
  }

  private let now = Date(timeIntervalSince1970: 1_800_000_000)
  private var calendar: Calendar {
    var result = Calendar(identifier: .gregorian)
    result.timeZone = .gmt
    return result
  }

  private var allCards: TodayHealthSnapshot {
    let date = now.addingTimeInterval(-60)
    let summary = SleepSummary(
      startDate: date.addingTimeInterval(-3600), endDate: date, stageDurations: [
        .awake: 30,
        .core: 1800,
        .asleep: 0,
        .rem: 600,
        .deep: 900,
      ]
    )
    let readings: [TodayHealthMetric: TodayHealthReading] = [
      .heartRate: .heartRate(.init(
        latest: .init(beatsPerMinute: 80, date: date), averageBPM: 80, minimumBPM: 80, maximumBPM: 80,
        buckets: [.init(lowerBoundBPM: 80, upperBoundBPM: 100, count: 1)]
      )),
      .bloodOxygen: .bloodOxygen(.init(saturation: 0.97, date: date)),
      .respiratoryRate: .respiratoryRateAverage(.init(day: calendar.startOfDay(for: now), value: 14.125)),
      .heartRateVariability: .heartRateVariability(
        .init(sdnnMilliseconds: 27, date: date),
        assessment: .init(
          todayValue: 22,
          status: .compared(difference: -5, position: .belowRange),
          window: .twoWeeks,
          baselineMedian: 27
        )
      ),
      .restingHeartRate: .restingHeartRate(
        nil,
        assessment: .init(todayValue: nil, status: .noCurrentReading, window: .oneWeek)
      ),
      .vo2Max: .vo2Max(
        .init(millilitersPerKilogramPerMinute: 42.5, date: date.addingTimeInterval(-30 * 86400)),
        assessment: .init(
          todayValue: 42.5, status: .compared(difference: 2.5, position: .aboveRange),
          window: .ninetyDays, baselineMedian: 40
        )
      ),
    ]
    return TodayHealthSnapshot(
      readings: readings,
      sleep: summary,
      sleepHeartRate: .init(
        todayValue: 56.5,
        status: .compared(difference: -1.5, position: .withinRange),
        window: .fourWeeks,
        baselineMedian: 58
      )
    )
  }

  @Test func `one sealed binary plist restores every card without a database`() async throws {
    defer { UserDefaults.standard.removeObject(forKey: name) }
    #expect(try await store.read(now: now, calendar: calendar) == nil)
    let snapshot = allCards
    try await store.replace(snapshot, asOf: now, timeZone: .gmt)
    let data = try #require(UserDefaults.standard.data(forKey: name))
    let key = try SymmetricKey(data: Data(contentsOf: keyURL))
    let plaintext = try AES.GCM.open(AES.GCM.SealedBox(combined: data), using: key)
    #expect(plaintext.starts(with: "bplist00".utf8))
    let reopened = TodaySnapshotStore(name: name, directory: directory.url)
    #expect(try await reopened.read(now: now, calendar: calendar) == snapshot)
  }

  @Test func `VO2 Max restores sparse readings only inside the verified local history`() throws {
    var local = calendar
    local.timeZone = try #require(TimeZone(identifier: "Asia/Kathmandu"))
    let first = try #require(local.date(byAdding: .day, value: -89, to: local.startOfDay(for: now)))
    for date in [first.addingTimeInterval(-1), first, now] {
      let reading = TodayHealthReading.vo2Max(
        .init(millilitersPerKilogramPerMinute: 41.2, date: date),
        assessment: .init(todayValue: 41.2, status: .building, window: nil)
      )
      let snapshot = TodayHealthSnapshot(readings: [.heartRate: .empty, .vo2Max: reading], sleep: nil)
      let stored = try #require(try StoredTodaySnapshot(snapshot, asOf: now, timeZone: local.timeZone))
      #expect(try stored.preview(now: now, calendar: local) == (date == first ? snapshot : preview))
    }
  }

  @Test func `a sleep heart rate baseline can change without a current reading or other cards`() async throws {
    defer { UserDefaults.standard.removeObject(forKey: name) }
    for median in [58.5, 59] {
      let snapshot = TodayHealthSnapshot(
        readings: [:],
        sleep: nil,
        sleepHeartRate: .init(todayValue: nil, status: .noCurrentReading, window: .oneWeek, baselineMedian: median)
      )
      try await store.replace(snapshot, asOf: now, timeZone: .gmt)
      #expect(try await store.read(now: now, calendar: calendar) == snapshot)
    }
    try await store.replace(.init(readings: [:], sleep: nil), asOf: now, timeZone: .gmt)
    #expect(try await store.read(now: now, calendar: calendar) == nil)
  }

  @Test func `invalid sleep heart rate assessments are dropped without losing other cards`() throws {
    let invalid: [TodayBaselineAssessment] = [
      .init(todayValue: 0, status: .building, window: nil),
      .init(todayValue: nil, status: .noCurrentReading, window: .oneWeek, baselineMedian: .infinity),
      .init(todayValue: 52, status: .noCurrentReading, window: .oneWeek, baselineMedian: 55),
      .init(
        todayValue: 52,
        status: .compared(difference: 3, position: .belowRange),
        window: .oneWeek,
        baselineMedian: 55
      ),
    ]
    for assessment in invalid {
      let snapshot = TodayHealthSnapshot(readings: preview.readings, sleep: nil, sleepHeartRate: assessment)
      let stored = try #require(try StoredTodaySnapshot(snapshot, asOf: now, timeZone: .gmt))
      #expect(try stored.preview(now: now, calendar: calendar) == preview)
    }
  }

  @Test func `legacy readings without a daily mean or baseline window are skipped independently`() throws {
    let date = calendar.startOfDay(for: now)
    let legacy: [String: Any] = [
      "asOf": now,
      "timeZoneIdentifier": calendar.timeZone.identifier,
      "readings": [
        "respiratoryRate": ["latest": ["_0": ["value": 14.0, "date": date]]],
        "restingHeartRate": ["baseline": ["_2": ["missing": [:]]]],
        "bloodOxygen": ["latest": ["_0": ["value": 0.97, "date": date]]],
      ],
    ]
    let data = try PropertyListSerialization.data(fromPropertyList: legacy, format: .binary, options: 0)
    let stored = try PropertyListDecoder().decode(StoredTodaySnapshot.self, from: data)
    let snapshot = try #require(try stored.preview(now: now, calendar: calendar))
    #expect(snapshot.readings == [.bloodOxygen: .bloodOxygen(.init(saturation: 0.97, date: date))])
    #expect(snapshot.sleepHeartRate == nil)
  }

  @Test func `only a positive finite respiratory average for the local day start is restored`() throws {
    var local = calendar
    local.timeZone = try #require(TimeZone(identifier: "Asia/Kathmandu"))
    let day = local.startOfDay(for: now)
    func restored(day: Date, value: Double) throws -> TodayHealthSnapshot? {
      let snapshot = TodayHealthSnapshot(
        readings: [.respiratoryRate: .respiratoryRateAverage(.init(day: day, value: value))], sleep: nil
      )
      let stored = try #require(try StoredTodaySnapshot(snapshot, asOf: now, timeZone: local.timeZone))
      return try stored.preview(now: now, calendar: local)
    }

    #expect(try restored(day: day, value: 14.125) != nil)
    #expect(try restored(day: day.addingTimeInterval(-86400), value: 14) == nil)
    #expect(try restored(day: day.addingTimeInterval(1), value: 14) == nil)
    for value in [0.0, -1, Double.infinity, Double.nan] {
      #expect(try restored(day: day, value: value) == nil)
    }
  }

  @Test func `failed readings replace older cards and clearing revokes the key`() async throws {
    defer { UserDefaults.standard.removeObject(forKey: name) }
    let summary = SleepSummary(
      startDate: now.addingTimeInterval(-3600), endDate: now, stageDurations: [.deep: 3600]
    )
    let sleepOnly = TodayHealthSnapshot(readings: [:], sleep: summary)
    try await store.replace(sleepOnly, asOf: now, timeZone: .gmt)
    #expect(try await store.read(now: now, calendar: calendar) == sleepOnly)
    try await store.replace(previewWithSleepHeartRate, asOf: now, timeZone: .gmt)
    #expect(try await store.read(now: now, calendar: calendar) == previewWithSleepHeartRate)
    let partial = TodayHealthSnapshot(readings: [.heartRate: .empty, .bloodOxygen: .failed], sleep: nil)
    try await store.replace(partial, asOf: now, timeZone: .gmt)
    #expect(try await store.read(now: now, calendar: calendar) == preview)
    try await store.replace(.init(readings: [:], sleep: nil), asOf: now, timeZone: .gmt)
    #expect(UserDefaults.standard.data(forKey: name) == nil)
    #expect(!FileManager.default.fileExists(atPath: keyURL.path))
    #expect(try await store.read(now: now, calendar: calendar) == nil)
  }

  @Test func `a preview expires across midnight clock rollback zone changes and the seven day limit`() async throws {
    defer { UserDefaults.standard.removeObject(forKey: name) }
    let old = try #require(calendar.date(byAdding: .day, value: -7, to: now))
    let snapshot = TodayHealthSnapshot(
      readings: [.bloodOxygen: .bloodOxygen(.init(saturation: 0.97, date: old))], sleep: nil
    )
    try await store.replace(snapshot, asOf: now, timeZone: .gmt)
    #expect(try await store.read(now: now, calendar: calendar) != nil)
    #expect(try await store.read(now: now.addingTimeInterval(1), calendar: calendar) == nil)
    try await store.replace(previewWithSleepHeartRate, asOf: now, timeZone: .gmt)
    var other = calendar
    other.timeZone = try #require(TimeZone(identifier: "Asia/Tokyo"))
    #expect(try await store.read(now: now, calendar: other) == nil)
    #expect(try await store.read(now: now.addingTimeInterval(-1), calendar: calendar) == nil)
    let tomorrow = try #require(calendar.date(byAdding: .day, value: 1, to: now))
    #expect(try await store.read(now: tomorrow, calendar: calendar) == nil)
  }

  @Test func `tampering and a purged key do not expose or poison a preview`() async throws {
    defer { UserDefaults.standard.removeObject(forKey: name) }
    try await store.replace(preview, asOf: now, timeZone: .gmt)
    var data = try #require(UserDefaults.standard.data(forKey: name))
    data[0] ^= 1
    UserDefaults.standard.set(data, forKey: name)
    await #expect(throws: CryptoKitError.self) { try await store.read(now: now, calendar: calendar) }
    #expect(UserDefaults.standard.data(forKey: name) == nil)
    try await store.replace(preview, asOf: now, timeZone: .gmt)
    try FileManager.default.removeItem(at: keyURL)
    #expect(try await store.read(now: now, calendar: calendar) == nil)
    try await store.replace(preview, asOf: now, timeZone: .gmt)
    #expect(try await store.read(now: now, calendar: calendar) == preview)
  }

  @Test func `equal cards keep the same ciphertext until the day changes`() async throws {
    defer { UserDefaults.standard.removeObject(forKey: name) }
    try await store.replace(preview, asOf: now, timeZone: .gmt)
    let initial = try #require(UserDefaults.standard.data(forKey: name))
    try await store.replace(preview, asOf: now.addingTimeInterval(60), timeZone: .gmt)
    #expect(UserDefaults.standard.data(forKey: name) == initial)
    let tomorrow = try #require(calendar.date(byAdding: .day, value: 1, to: now))
    try await store.replace(preview, asOf: tomorrow, timeZone: .gmt)
    #expect(UserDefaults.standard.data(forKey: name) != initial)
    #expect(try await store.read(now: tomorrow, calendar: calendar) == preview)
  }
}
