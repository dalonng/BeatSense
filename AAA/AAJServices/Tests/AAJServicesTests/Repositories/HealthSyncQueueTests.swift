@testable import AAJServices
import AANModels
import Foundation
import Synchronization
import Testing

@Suite(.timeLimit(.minutes(1)))
struct HealthSyncQueueTests {
  private let midnight = Date(timeIntervalSince1970: 1_767_225_600)
  private var calendar: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    return calendar
  }

  @Test func `one import serves both windows when the original window closes`() async throws {
    let queue = HealthSyncQueue<Int>()
    let (gate, release) = AsyncStream.makeStream(of: Void.self)
    let first = await queue.start(.sleep, at: midnight, calendar: calendar) {
      for await _ in gate {}
      try Task.checkCancellation()
      return 1
    }
    let second = await queue.start(.sleep, at: midnight.addingTimeInterval(60), calendar: calendar) {
      Issue.record("The second window started a duplicate import")
      return 2
    }
    first.cancel()
    release.finish()

    await #expect(throws: CancellationError.self) { try await first.value }
    #expect(try await second.value == 1)
    // Only overlapping calls share work. A later event needs a fresh anchor check.
    #expect(try await queue.run(.sleep, at: midnight, calendar: calendar) { 3 } == 3)
  }

  @Test(arguments: [HealthSyncQueue<Int>.Source.sleep, .measurement(.heartRate)])
  func `a same-day rollback starts a fresh import that later windows can share`(
    source: HealthSyncQueue<Int>.Source
  ) async throws {
    let queue = HealthSyncQueue<Int>()
    let (gate, release) = AsyncStream.makeStream(of: Void.self)
    let committed = Mutex(false)
    let original = await queue.start(source, at: midnight + 3600, calendar: calendar) {
      for await _ in gate {}
      committed.withLock { $0 = true }
      return 1
    }
    let rollback = await queue.start(source, at: midnight + 60, calendar: calendar) {
      #expect(committed.withLock { $0 })
      return 2
    }
    let later = await queue.start(source, at: midnight + 120, calendar: calendar) { 3 }
    release.finish()
    #expect(try await original.value == 1)
    #expect(try await rollback.value == 2)
    #expect(try await later.value == 2)
  }

  @Test func `cancelling the final window cancels its import and allows a fresh one`() async throws {
    let queue = HealthSyncQueue<Int>()
    let (started, signal) = AsyncStream.makeStream(of: Void.self)
    let (gate, release) = AsyncStream.makeStream(of: Void.self)
    let cancelled = Mutex(false)
    let first = await queue.start(.sleep, at: midnight, calendar: calendar) {
      signal.finish()
      for await _ in gate {}
      cancelled.withLock { $0 = Task.isCancelled }
      return 1
    }
    for await _ in started {}
    first.cancel()
    release.finish()
    await #expect(throws: CancellationError.self) { try await first.value }
    #expect(cancelled.withLock { $0 })
    #expect(try await queue.run(.sleep, at: midnight, calendar: calendar) { 2 } == 2)
  }

  @Test func `a new wake day waits for the previous commit but another type can proceed`() async throws {
    let queue = HealthSyncQueue<Int>()
    let (gate, release) = AsyncStream.makeStream(of: Void.self)
    defer { release.finish() }
    let committed = Mutex(false)
    let first = await queue.start(.sleep, at: midnight, calendar: calendar) {
      for await _ in gate {}
      committed.withLock { $0 = true }
      return 1
    }
    let tomorrow = try #require(calendar.date(byAdding: .day, value: 1, to: midnight))
    let second = await queue.start(.sleep, at: tomorrow, calendar: calendar) {
      #expect(committed.withLock { $0 })
      return 2
    }

    let heartRate = try await queue.run(.measurement(.heartRate), at: midnight, calendar: calendar) { 3 }
    #expect(heartRate == 3)
    #expect(!committed.withLock { $0 })
    release.finish()
    #expect(try await first.value == 1)
    #expect(try await second.value == 2)
  }

  @Test(arguments: [
    HealthSyncQueue<Int>.Source.longevity(.heartPoints), .longevity(.restingHeartRate), .longevity(.vo2Max),
    .longevitySleep,
  ])
  func `a longevity notification after another window cutoff checks the newly committed anchor`(
    source: HealthSyncQueue<Int>.Source
  ) async throws {
    let queue = HealthSyncQueue<Int>()
    let (gate, release) = AsyncStream.makeStream(of: Void.self)
    let committed = Mutex(false)
    let initial = await queue.start(source, at: midnight, calendar: calendar) {
      for await _ in gate {}
      committed.withLock { $0 = true }
      return 1
    }
    let update = await queue.start(source, at: midnight + 30, calendar: calendar) {
      #expect(committed.withLock { $0 })
      return 2
    }
    release.finish()
    #expect(try await initial.value == 1)
    #expect(try await update.value == 2)
  }

  @Test func `a sleep correction cannot join an HRV projection for the previous revision`() async throws {
    let queue = HealthSyncQueue<Int>()
    let (gate, release) = AsyncStream.makeStream(of: Void.self)
    let type = HealthSyncQueue<Int>.Source.measurement(.heartRateVariability)
    let first = await queue.start(type, at: midnight, calendar: calendar, sleepRevision: UUID()) {
      for await _ in gate {}
      return 1
    }
    let next = await queue.start(type, at: midnight, calendar: calendar, sleepRevision: UUID()) { 2 }
    release.finish()
    #expect(try await first.value == 1)
    #expect(try await next.value == 2)
  }

  @Test func `an import failure reaches each waiter and a later request retries`() async throws {
    enum Failure: Error { case commit }
    let queue = HealthSyncQueue<Int>()
    let (gate, release) = AsyncStream.makeStream(of: Void.self)
    let first = await queue.start(.measurement(.heartRate), at: midnight, calendar: calendar) {
      for await _ in gate {}
      throw Failure.commit
    }
    let second = await queue.start(.measurement(.heartRate), at: midnight, calendar: calendar) { 2 }
    release.finish()
    await #expect(throws: Failure.commit) { try await first.value }
    await #expect(throws: Failure.commit) { try await second.value }
    #expect(try await queue.run(.measurement(.heartRate), at: midnight, calendar: calendar) { 3 } == 3)
  }
}

private extension HealthSyncQueue where Value == Int {
  /// Start on the queue's actor so run has registered its consumer before this handle is returned.
  func start(
    _ type: Source, at date: Date, calendar: Calendar, sleepRevision: UUID? = nil,
    operation: @escaping @Sendable () async throws -> Int
  ) -> Task<Int, any Error> {
    Task.immediate { try await run(
      type,
      at: date,
      calendar: calendar,
      sleepRevision: sleepRevision,
      operation: operation
    ) }
  }
}
