import AAMStorages
import AANModels
import Dependencies
import Foundation

public struct TodaySnapshotRepository: Sendable {
  private let store: TodaySnapshotStore

  public init(store: TodaySnapshotStore = .shared) {
    self.store = store
  }

  public func snapshot(now: Date = .now, calendar: Calendar = .current) async throws -> TodayHealthSnapshot? {
    try await store.read(now: now, calendar: calendar)
  }

  public func replace(
    _ snapshot: TodayHealthSnapshot, asOf: Date,
    timeZone: TimeZone, started: ContinuousClock.Instant
  ) async throws {
    try await store.replace(snapshot, asOf: asOf, timeZone: timeZone, started: started)
  }
}

private enum TodaySnapshotRepositoryKey: DependencyKey {
  static let liveValue = TodaySnapshotRepository()
}

public extension DependencyValues {
  var todaySnapshotRepository: TodaySnapshotRepository {
    get { self[TodaySnapshotRepositoryKey.self] }
    set { self[TodaySnapshotRepositoryKey.self] = newValue }
  }
}
