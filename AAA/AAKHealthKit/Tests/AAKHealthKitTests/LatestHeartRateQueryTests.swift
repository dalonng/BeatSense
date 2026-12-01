@testable import AAKHealthKit
import Foundation
import HealthKit
import Testing

struct LatestHeartRateQueryTests {
  private let interval = DateInterval(start: Date(timeIntervalSinceReferenceDate: 100), duration: 4)

  @Test func `a query without a visible measurement returns nil`() throws {
    #expect(try LatestHeartRateQuery.sample(quantity: nil, interval: nil) == nil)
  }

  @Test func `a measurement uses beats per minute and its end time`() throws {
    let quantity = HKQuantity(unit: .count().unitDivided(by: .second()), doubleValue: 1.25)
    let sample = try #require(try LatestHeartRateQuery.sample(quantity: quantity, interval: interval))

    #expect(sample.beatsPerMinute == 75)
    #expect(sample.date == interval.end)
  }

  @Test func `a partial measurement is invalid`() {
    let quantity = HKQuantity(unit: .count().unitDivided(by: .minute()), doubleValue: 75)
    #expect(throws: HeartRateReadError.invalidMeasurement) {
      try LatestHeartRateQuery.sample(quantity: quantity, interval: nil)
    }
    #expect(throws: HeartRateReadError.invalidMeasurement) {
      try LatestHeartRateQuery.sample(quantity: nil, interval: interval)
    }
  }

  @Test(arguments: [0.0, -1.0]) func `nonpositive heart rates are invalid`(value: Double) {
    let quantity = HKQuantity(unit: .count().unitDivided(by: .minute()), doubleValue: value)
    #expect(throws: HeartRateReadError.invalidMeasurement) {
      try LatestHeartRateQuery.sample(quantity: quantity, interval: interval)
    }
  }

  @Test func `a quantity with an incompatible unit is invalid`() {
    let quantity = HKQuantity(unit: .meter(), doubleValue: 75)
    #expect(throws: HeartRateReadError.invalidMeasurement) {
      try LatestHeartRateQuery.sample(quantity: quantity, interval: interval)
    }
  }

  @Test func `a pre-cancelled read throws cancellation`() async {
    let store = HKHealthStore()
    await withTaskGroup(of: Void.self) { group in
      group.cancelAll()
      group.addTask {
        await #expect(throws: CancellationError.self) {
          try await LatestHeartRateQuery().result(for: store)
        }
      }
    }
  }
}
