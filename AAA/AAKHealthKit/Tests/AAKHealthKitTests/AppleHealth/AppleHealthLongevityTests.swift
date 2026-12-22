@testable import AAKHealthKit
import AANModels
import Foundation
import HealthKit
import Testing

struct AppleHealthLongevityTests {
  private let start = Date(timeIntervalSinceReferenceDate: 100)

  @Test func `only reported categories with a matching reference table yield a cohort`() {
    #expect(HealthKitDataSource.referenceSex(for: .male) == .male)
    #expect(HealthKitDataSource.referenceSex(for: .female) == .female)
    #expect(HealthKitDataSource.referenceSex(for: .other) == nil)
    #expect(HealthKitDataSource.referenceSex(for: .notSet) == nil)
  }

  @Test func `effort uses METs and clips the same observation to consecutive visible pages`() async throws {
    let store = HKHealthStore()
    let first = DateInterval(start: start, duration: 60)
    let second = DateInterval(start: first.end, duration: 60)
    let unit = HKUnit.kilocalorie().unitDivided(by: .gramUnit(with: .kilo)).unitDivided(by: .minute())
    let sample = HKQuantitySample(
      type: HKQuantityType(.physicalEffort), quantity: HKQuantity(unit: unit, doubleValue: 0.1),
      start: start.addingTimeInterval(-60), end: first.end.addingTimeInterval(30)
    )
    let preceding = try await HealthKitDataSource.physicalEffort(samples: [sample], in: first, store: store)
    let following = try await HealthKitDataSource.physicalEffort(samples: [sample], in: second, store: store)
    #expect(preceding.map(\.interval) == [first])
    #expect(following.map(\.interval) == [DateInterval(start: first.end, duration: 30)])
    for entry in preceding + following {
      #expect(abs(entry.mets - 6.0) < 0.000001)
    }
  }

  @Test func `effort ignores zero length observations and records touching the window`() async throws {
    let interval = DateInterval(start: start, duration: 60)
    let samples = [
      DateInterval(start: start.addingTimeInterval(-30), end: start),
      DateInterval(start: start.addingTimeInterval(30), duration: 0),
      DateInterval(start: interval.end, duration: 30),
    ].map { dates in
      HKQuantitySample(
        type: HKQuantityType(.physicalEffort),
        quantity: HKQuantity(unit: HKUnit(from: "kcal/kg.hr"), doubleValue: 4),
        start: dates.start, end: dates.end
      )
    }
    let result = try await HealthKitDataSource.physicalEffort(samples: samples, in: interval, store: HKHealthStore())
    #expect(result.isEmpty)
  }

  @Test func `cancelled longevity requests stop before querying or registering observers`() async {
    await withTaskGroup(of: Void.self) { group in
      group.cancelAll()
      group.addTask {
        let client = AppleHealthClient()
        let interval = DateInterval(start: start, duration: 60)
        await #expect(throws: CancellationError.self) { try await client.referenceSex() }
        await #expect(throws: CancellationError.self) { try await client.physicalEffort(in: interval) }
        await #expect(throws: CancellationError.self) { try await client.mainSleeps(in: interval, calendar: .current) }
        await #expect(throws: CancellationError.self) { try await client.observePhysicalEffort {} }
      }
    }
  }
}
