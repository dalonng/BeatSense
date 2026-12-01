@testable import AAKHealthKit
import AANModels
import Foundation
import HealthKit
import Testing

struct SleepSampleQueryTests {
  private let window = DateInterval(start: Date(timeIntervalSinceReferenceDate: 100), duration: 100)

  @Test(arguments: [
    (HKCategoryValueSleepAnalysis.asleepUnspecified, SleepSample.State.asleep),
    (.asleepCore, .core),
    (.asleepDeep, .deep),
    (.asleepREM, .rem),
    (.awake, .awake),
  ])
  func `records retain their stage and original endpoints across both window boundaries`(
    value: HKCategoryValueSleepAnalysis, state: SleepSample.State
  ) throws {
    let query = try SleepSampleQuery(in: window)
    let sample = makeSample(value, start: 90, duration: 120)
    #expect(query.sample(from: sample) == SleepSample(
      interval: DateInterval(start: sample.startDate, end: sample.endDate),
      state: state
    ))
  }

  @Test func `partially overlapping samples preserve their full duration`() throws {
    let query = try SleepSampleQuery(in: window)
    for start: TimeInterval in [90, 190] {
      let sample = makeSample(.asleepDeep, start: start, duration: 20)
      #expect(query.sample(from: sample)?.interval == DateInterval(start: sample.startDate, end: sample.endDate))
    }
  }

  @Test func `in-bed records and samples only touching the window are excluded`() throws {
    let query = try SleepSampleQuery(in: window)
    #expect(query.sample(from: makeSample(.inBed, start: 110, duration: 5)) == nil)
    #expect(query.sample(from: makeSample(.asleepDeep, start: 90, duration: 10)) == nil)
    #expect(query.sample(from: makeSample(.asleepDeep, start: 200, duration: 10)) == nil)
  }

  @Test(arguments: [0.0, Double.infinity])
  func `empty and nonfinite windows throw invalid argument`(duration: TimeInterval) {
    let invalidWindow = DateInterval(start: window.start, duration: duration)
    #expect(throws: HKError(.errorInvalidArgument)) {
      try SleepSampleQuery(in: invalidWindow)
    }
  }

  @Test func `a pre-cancelled query throws cancellation`() async throws {
    let query = try SleepSampleQuery(in: window)
    await withTaskGroup(of: Void.self) { group in
      group.cancelAll()
      group.addTask {
        await #expect(throws: CancellationError.self) {
          try await query.result(for: HKHealthStore())
        }
      }
    }
  }

  private func makeSample(
    _ value: HKCategoryValueSleepAnalysis,
    start: TimeInterval,
    duration: TimeInterval
  ) -> HKCategorySample {
    let date = Date(timeIntervalSinceReferenceDate: start)
    return HKCategorySample(
      type: HKCategoryType(.sleepAnalysis), value: value.rawValue, start: date, end: date.addingTimeInterval(duration)
    )
  }
}
