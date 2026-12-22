@testable import AAKHealthKit
import AANModels
import Foundation
import HealthKit
import Testing

struct AppleHealthClientTests {
  @Test(arguments: [
    QuantityCase(metric: .bloodOxygen, identifier: .oxygenSaturation, unit: .percent(), value: 0.975, expected: 0.975),
    QuantityCase(
      metric: .respiratoryRate,
      identifier: .respiratoryRate,
      unit: .count().unitDivided(by: .second()),
      value: 0.25,
      expected: 15
    ),
    QuantityCase(
      metric: .heartRateVariability,
      identifier: .heartRateVariabilitySDNN,
      unit: .second(),
      value: 0.048,
      expected: 48
    ),
    QuantityCase(
      metric: .restingHeartRate,
      identifier: .restingHeartRate,
      unit: .count().unitDivided(by: .second()),
      value: 1,
      expected: 60
    ),
    QuantityCase(
      metric: .vo2Max,
      identifier: .vo2Max,
      unit: .literUnit(with: .milli).unitDivided(by: .gramUnit(with: .kilo)).unitDivided(by: .second()),
      value: 0.75,
      expected: 45
    ),
  ]) func `converts a scalar sample with its identity, interval, and normalized unit`(input: QuantityCase) async throws {
    let start = Date(timeIntervalSinceReferenceDate: 100)
    let end = start.addingTimeInterval(4)
    let device = HKDevice(
      name: nil, manufacturer: nil, model: nil, hardwareVersion: nil, firmwareVersion: nil,
      softwareVersion: nil, localIdentifier: "transient-device-id", udiDeviceIdentifier: nil
    )
    let sample = HKQuantitySample(
      type: HKQuantityType(input.identifier),
      quantity: HKQuantity(unit: input.unit, doubleValue: input.value),
      start: start,
      end: end,
      device: device,
      metadata: nil
    )

    let measurements = try await HealthKitDataSource.measurements(
      for: input.metric,
      samples: [sample],
      in: DateInterval(start: start, end: end.addingTimeInterval(1)),
      store: HKHealthStore()
    )
    let measurement = try #require(measurements.first)
    #expect(measurements.count == 1)
    #expect(measurement.metric == input.metric)
    #expect(measurement.healthKitUUID == sample.uuid)
    #expect(measurement.ordinal == 0)
    #expect(measurement.startDate == start)
    #expect(measurement.endDate == end)
    // Converting compound units such as mL/kg/s to mL/kg/min can round by one ULP.
    #expect(abs(measurement.value - input.expected) <= input.expected.ulp)
    #expect(measurement.sourceIdentifier == sample.sourceRevision.source.bundleIdentifier)
    #expect(measurement.deviceIdentifier == sample.sourceRevision.productType)
    #expect(measurement.deviceIdentifier != device.localIdentifier)
  }

  @Test func `a zero VO2 Max estimate cannot displace a valid earlier measurement`() async throws {
    let metric = TodayHealthMetric.vo2Max
    let window = DateInterval(start: Date(timeIntervalSinceReferenceDate: 0), duration: 3600)
    let samples = [42.6, 0.0].enumerated().map { index, value in
      let date = window.start.addingTimeInterval(Double(index))
      return HKQuantitySample(
        type: HKQuantityType(.vo2Max), quantity: HKQuantity(unit: metric.healthKitUnit, doubleValue: value),
        start: date, end: date
      )
    }
    let results = try await HealthKitDataSource.measurements(
      for: metric, samples: samples, in: window, store: HKHealthStore()
    )
    #expect(results.map(\.healthKitUUID) == [samples[0].uuid])
  }

  @Test func `reads overlapping parent samples only within the requested date window`() throws {
    let types: [(TodayHealthMetric, HKQuantityTypeIdentifier)] = [
      (.heartRate, .heartRate),
      (.bloodOxygen, .oxygenSaturation),
      (.respiratoryRate, .respiratoryRate),
      (.restingHeartRate, .restingHeartRate),
      (.heartRateVariability, .heartRateVariabilitySDNN),
      (.vo2Max, .vo2Max),
    ]
    let start = Date(timeIntervalSinceReferenceDate: 100)
    let end = start.addingTimeInterval(10)
    for (metric, identifier) in types {
      let samplePredicate = HealthKitDataSource.measurementPredicate(
        for: metric,
        in: DateInterval(start: start, end: end)
      )
      #expect(samplePredicate.sampleType == HKQuantityType(identifier))
      let predicate = try #require(samplePredicate.nsPredicate)
      #expect(predicate.evaluate(with: makeOxygen(start: start.addingTimeInterval(-1), end: end.addingTimeInterval(1))))
      #expect(!predicate.evaluate(with: makeOxygen(start: end.addingTimeInterval(1), end: end.addingTimeInterval(2))))
    }
  }

  @Test func `measurement endpoints use a half-open window and ties have stable ordering`() async throws {
    let start = Date(timeIntervalSinceReferenceDate: 100)
    let middle = start.addingTimeInterval(5)
    let end = start.addingTimeInterval(10)
    let lower = makeOxygen(start: start.addingTimeInterval(-5), end: start)
    let upper = makeOxygen(start: middle, end: end)
    let firstTie = makeOxygen(start: start, end: middle)
    let secondTie = makeOxygen(start: middle, end: middle)
    let before = makeOxygen(start: start.addingTimeInterval(-2), end: start.addingTimeInterval(-1))
    let expected = [firstTie.uuid, secondTie.uuid].sorted() + [lower.uuid]
    let result = try await HealthKitDataSource.measurements(
      for: .bloodOxygen, samples: [upper, lower, secondTie, before, firstTie],
      in: DateInterval(start: start, end: end), store: HKHealthStore()
    )
    #expect(result.map(\.healthKitUUID) == expected)
    #expect(result.map(\.endDate) == [middle, middle, start])
  }

  @Test func `an empty window returns no measurements without a HealthKit request`() async throws {
    let window = DateInterval(start: .distantPast, duration: 0)
    #expect(try await AppleHealthClient().measurements(for: .heartRate, in: window).isEmpty)
  }

  @Test func `access checks cover only requested samples without a history cutoff`() {
    let predicates = HealthKitDataSource.readAccessPredicates
    let types: Set<HKObjectType> = Set(predicates.map(\.sampleType))
    #expect(types == AppleHealthReadScope.samples.readTypes)
    #expect(predicates.allSatisfy { $0.nsPredicate == nil })
  }

  @Test func `pre-cancelled reads stop before accessing the health store`() async {
    let client = AppleHealthClient()
    await withTaskGroup(of: Void.self) { group in
      group.cancelAll()
      group.addTask {
        await #expect(throws: CancellationError.self) {
          try await client.ageInMonths(asOf: .now, timeZone: .gmt)
        }
        await #expect(throws: CancellationError.self) {
          try await client.hasReadAccess()
        }
        await #expect(throws: CancellationError.self) {
          try await client.latestHeartRate()
        }
        await #expect(throws: CancellationError.self) {
          try await client.measurements(for: .heartRate, in: DateInterval(start: .distantPast, duration: 1))
        }
      }
    }
  }

  private func makeOxygen(start: Date, end: Date) -> HKQuantitySample {
    HKQuantitySample(
      type: HKQuantityType(.oxygenSaturation),
      quantity: HKQuantity(unit: .percent(), doubleValue: 0.95),
      start: start,
      end: end
    )
  }

  struct QuantityCase: Sendable {
    let metric: TodayHealthMetric
    let identifier: HKQuantityTypeIdentifier
    let unit: HKUnit
    let value: Double
    let expected: Double
  }
}
