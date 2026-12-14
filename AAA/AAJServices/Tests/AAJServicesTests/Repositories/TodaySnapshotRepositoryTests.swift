@testable import AAJServices
@testable import AAMStorages
import AANModels
import Foundation
import Testing

struct TodaySnapshotRepositoryTests {
  @Test func `an older window cannot resurrect a cleared preview`() async throws {
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { #expect(throws: Never.self) { try FileManager.default.removeItem(at: directory) } }
    let name = UUID().uuidString
    defer { UserDefaults.standard.removeObject(forKey: name) }
    let store = TodaySnapshotStore(name: name, directory: directory)
    let repository = TodaySnapshotRepository(store: store)
    let otherWindow = TodaySnapshotRepository(store: store)
    let preview = TodayHealthSnapshot(readings: [.heartRate: .empty], sleep: nil)
    let first = ContinuousClock.now
    let date = Date.now
    try await repository.replace(
      preview, asOf: date, timeZone: .current, started: first
    )
    #expect(try await repository.snapshot(now: date)?.readings[.heartRate] == .empty)
    try await otherWindow.replace(
      .init(readings: [:], sleep: nil), asOf: date, timeZone: .current, started: first.advanced(by: .seconds(2))
    )
    try await repository.replace(
      preview, asOf: date, timeZone: .current,
      started: first.advanced(by: .seconds(1))
    )
    #expect(try await repository.snapshot(now: date) == nil)
  }
}
