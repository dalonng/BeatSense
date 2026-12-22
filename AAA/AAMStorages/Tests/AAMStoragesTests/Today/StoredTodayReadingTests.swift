@testable import AAMStorages
import AANModels
import Foundation
import Testing

struct StoredTodayReadingTests {
  private let interval = DateInterval(start: Date(timeIntervalSinceReferenceDate: 0), duration: 60)

  @Test func `baseline previews distinguish missing samples and zero SDNN from zero resting heart rate`() {
    let zero = StoredTodayReading.baseline(.init(value: 0, date: interval.start), 0, .building, windowDays: nil)
    let absent = StoredTodayReading.baseline(nil, 0, .building, windowDays: nil)
    #expect(zero.reading(for: .restingHeartRate, in: interval, dayStart: interval.start) == nil)
    #expect(zero.reading(for: .heartRateVariability, in: interval, dayStart: interval.start) == nil)
    let sleep = StoredTodayReading.sleepHRV(
      .init(value: 0, date: interval.start),
      0,
      .building,
      windowDays: nil,
      median: nil
    )
    #expect(sleep.reading(for: .heartRateVariability, in: interval, dayStart: interval.start) != nil)
    #expect(absent.reading(for: .restingHeartRate, in: interval, dayStart: interval.start) != nil)
  }

  @Test func `baseline previews reject missing or unsupported windows without inventing a comparison`() {
    for days in [nil, 0, 6, 15, 29, 90] {
      let preview = StoredTodayReading.baseline(nil, nil, .missing, windowDays: days)
      #expect(preview.reading(for: .restingHeartRate, in: interval, dayStart: interval.start) == nil)
    }
    let building = StoredTodayReading.sleepHRV(nil, nil, .building, windowDays: 7, median: nil)
    #expect(building.reading(for: .heartRateVariability, in: interval, dayStart: interval.start) == nil)
  }

  @Test func `VO2 Max previews reject inconsistent samples and comparisons`() {
    let sample = StoredTodayReading.Sample(value: 42, date: interval.start)
    let invalid: [StoredTodayReading] = [
      .baseline(nil, 42, .building, windowDays: nil),
      .baseline(.init(value: 0, date: interval.start), 0, .building, windowDays: nil),
      .baseline(sample, 40, .building, windowDays: nil),
      .baseline(sample, 42, .missing, windowDays: 90, median: 40),
      .baseline(sample, 42, .above(2), windowDays: 28, median: 40),
      .baseline(sample, 42, .above(2), windowDays: 90, median: nil),
      .baseline(sample, 42, .above(3), windowDays: 90, median: 40),
    ]
    for preview in invalid {
      #expect(preview.reading(for: .vo2Max, in: interval, dayStart: interval.start) == nil)
    }
  }

  @Test func `blood oxygen previews honor both fraction endpoints and exclude the interval end`() {
    func restored(_ value: Double, at date: Date) -> TodayHealthReading? {
      StoredTodayReading.latest(.init(value: value, date: date))
        .reading(for: .bloodOxygen, in: interval, dayStart: interval.start)
    }
    #expect(restored(0, at: interval.start) != nil)
    #expect(restored(1, at: interval.start) != nil)
    #expect(restored(1, at: interval.end) == nil)
    for invalid in [Double.nan, .infinity, -0.1, 1.01] {
      #expect(restored(invalid, at: interval.start) == nil)
    }
  }

  @Test func `heart previews require distinct canonical buckets and a sum that cannot overflow`() {
    func restored(_ buckets: [StoredTodayReading.Bucket]) -> TodayHealthReading? {
      StoredTodayReading.heart(
        .init(value: 240, date: interval.start), average: 160, minimum: 80, maximum: 240, buckets: buckets
      ).reading(for: .heartRate, in: interval, dayStart: interval.start)
    }
    let normal = StoredTodayReading.Bucket(lower: 80, upper: 100, count: 1)
    let last = StoredTodayReading.Bucket(lower: 240, upper: nil, count: 1)
    #expect(restored([normal, last]) != nil)
    #expect(restored([]) == nil)
    #expect(restored([normal, normal]) == nil)
    #expect(restored([.init(lower: 81, upper: 101, count: 1)]) == nil)
    #expect(restored([.init(lower: 80, upper: nil, count: 1)]) == nil)
    #expect(restored([.init(lower: 240, upper: 260, count: 1)]) == nil)
    #expect(restored([.init(lower: .max, upper: nil, count: 1)]) == nil)
    #expect(restored([.init(lower: 80, upper: 100, count: 0)]) == nil)
    #expect(restored([.init(lower: 80, upper: 100, count: .max), last]) == nil)
  }
}
