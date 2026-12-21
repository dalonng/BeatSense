@testable import AAJServices
import AAKHealthKit
@testable import AAMStorages
import AANModels
import Foundation
import Testing

struct HealthMeasurementRepositoryTests {
  @Test(.timeLimit(.minutes(1))) func `older imports yield to other types and coalesce queued refreshes`() async {
    let backfill = HealthHistoryBackfill()
    let (events, output) = AsyncStream.makeStream(of: String.self)
    await backfill.schedule(.init(type: .measurement(.heartRate)) { allowRestart in
      guard allowRestart else {
        output.yield("continued")
        output.finish()
        return false
      }
      output.yield("first")
      await backfill.schedule(.init(type: .sleep) { _ in
        output.yield("superseded")
        return false
      })
      await backfill.schedule(.init(type: .sleep) { _ in
        output.yield("sleep")
        return false
      })
      return true
    })
    var order: [String] = []
    for await event in events {
      order.append(event)
    }
    #expect(order == ["first", "sleep", "continued"])
  }

  @Test(.timeLimit(
    .minutes(1)
  )) func `older imports wait for active foreground refreshes and pause between pages`() async {
    let backfill = HealthHistoryBackfill()
    let (events, output) = AsyncStream.makeStream(of: String.self)
    let (firstPageStarted, markFirstPageStarted) = AsyncStream.makeStream(of: Void.self)

    await backfill.beginForegroundRefresh()
    await backfill.beginForegroundRefresh()
    await backfill.schedule(.init(type: .measurement(.heartRate)) { allowRestart in
      if allowRestart {
        output.yield("page1")
        await backfill.beginForegroundRefresh()
        markFirstPageStarted.yield()
        markFirstPageStarted.finish()
        return true
      }
      output.yield("page2")
      output.finish()
      return false
    })

    // Ending only one nested foreground refresh keeps backfill paused.
    await backfill.endForegroundRefresh()
    await Task.yield()
    output.yield("stillPaused")

    // Ending the last foreground refresh starts page 1, which re-enters foreground priority before page 2.
    await backfill.endForegroundRefresh()
    for await _ in firstPageStarted {}
    await Task.yield()
    output.yield("pausedBetweenPages")

    await backfill.endForegroundRefresh()
    // Extra end calls are safe no-ops.
    await backfill.endForegroundRefresh()

    var order: [String] = []
    for await event in events {
      order.append(event)
    }
    #expect(order == ["stillPaused", "page1", "pausedBetweenPages", "page2"])
  }

  @Test func `persisted history alone does not grant access to charts on a new launch`() async throws {
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { #expect(throws: Never.self) { try FileManager.default.removeItem(at: directory) } }
    let store = HealthMeasurementStore(storage: .init(directory: directory))
    let day = Calendar.current.startOfDay(for: .now)
    let interval = DateInterval(start: day, duration: 3600)
    let sample = HealthMeasurement(
      metric: .heartRate, healthKitUUID: UUID(), ordinal: 0, startDate: day, endDate: day,
      value: 65, sourceIdentifier: "test", deviceIdentifier: nil
    )
    let changes = HealthMeasurementChanges(scope: .fullWindow, measurements: [sample], cursor: nil)
    try await store.apply(changes, for: .heartRate, in: interval) { _ in
      HealthTrend(readings: [DailyHealthValue(day: day, value: 65)], baseline: nil)
    }
    let repository = HealthMeasurementRepository(store: store)
    #expect(try await store.trend(for: .heartRate).readings.count == 1)
    #expect(try await repository.measurements(for: .heartRate, in: interval).isEmpty)
    await #expect(throws: AppleHealthError.queryFailed) {
      try await repository.sleepHeartRateMeasurements(
        in: DateInterval(start: day.addingTimeInterval(-3600), end: interval.end), revision: UUID()
      )
    }
    await #expect(throws: AppleHealthError.queryFailed) {
      try await repository.trend(for: .heartRate, in: interval, calendar: .current)
    }
  }

  @Test func `cancelled and invalid requests stop before opening the store or querying HealthKit`() async {
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
    let repository = HealthMeasurementRepository(store: HealthMeasurementStore(storage: .init(directory: directory)))
    let interval = DateInterval(start: .now, duration: 0)
    await #expect(throws: AppleHealthError.queryFailed) {
      try await repository.synchronize(.heartRate, in: interval, calendar: .current) { _ in
        HealthTrend(readings: [], baseline: nil)
      }
    }
    await withTaskGroup(of: Void.self) { group in
      group.cancelAll()
      group.addTask {
        await #expect(throws: CancellationError.self) {
          try await repository.sleepHeartRateMeasurements(in: interval, revision: UUID())
        }
        await #expect(throws: CancellationError.self) {
          try await repository.synchronize(.heartRate, in: interval, calendar: .current) { _ in
            HealthTrend(readings: [], baseline: nil)
          }
        }
      }
    }
    #expect(!FileManager.default.fileExists(atPath: directory.path()))
  }
}
