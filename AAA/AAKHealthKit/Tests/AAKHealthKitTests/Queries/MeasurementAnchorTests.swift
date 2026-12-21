@testable import AAKHealthKit
import AANModels
import Foundation
import HealthKit
import Testing

struct MeasurementAnchorTests {
  private let window = DateInterval(start: Date(timeIntervalSince1970: 1000), duration: 3600)

  @Test(arguments: TodayHealthMetric.allCases)
  func `only recent baseline metrics replay imports made before product type matching`(
    metric: TodayHealthMetric
  ) throws {
    let anchor = MeasurementAnchor(start: window.start, value: HKQueryAnchor(fromValue: 42))
    let archive = try NSKeyedArchiver.archivedData(withRootObject: anchor.value, requiringSecureCoding: true)
    let previous = HealthMeasurementCursor(anchor: archive, predicateStart: window.start, window: window)
    let resumed = MeasurementAnchor.resume(previous, in: window, earliest: nil, recentMetric: metric)
    if metric == .heartRate || metric == .restingHeartRate || metric == .heartRateVariability {
      #expect(resumed == nil)
    } else {
      #expect(resumed?.value == anchor.value)
    }
    // Older history and sleep still resume the original archive format.
    #expect(MeasurementAnchor.resume(previous, in: window, earliest: nil)?.value == anchor.value)
    let next = try anchor.cursor(in: window, recentMetric: metric)
    #expect(MeasurementAnchor.resume(next, in: window, earliest: nil, recentMetric: metric)?.value == anchor.value)
  }

  @Test func `archived anchors preserve their predicate as the display interval rolls forward`() throws {
    let anchor = MeasurementAnchor(start: window.start, value: HKQueryAnchor(fromValue: 42))
    let cursor = try anchor.cursor(in: window)
    let next = DateInterval(start: window.start.addingTimeInterval(60), duration: window.duration)
    let resumed = try #require(MeasurementAnchor.resume(cursor, in: next, earliest: nil))
    #expect(resumed.start == window.start)
    #expect(resumed.value == anchor.value)
    #expect(MeasurementAnchor.resume(cursor, in: next, earliest: next.start) == nil)
    #expect(MeasurementAnchor.resume(cursor, in: DateInterval(start: window.start, duration: 60), earliest: nil) == nil)
    let earlier = DateInterval(start: window.start.addingTimeInterval(-1), end: window.end)
    #expect(MeasurementAnchor.resume(cursor, in: earlier, earliest: nil) == nil)
  }

  @Test func `corrupt and newly expanded limited access restart just the affected window`() throws {
    let limited = window.start.addingTimeInterval(600)
    let anchor = MeasurementAnchor(start: limited, value: HKQueryAnchor(fromValue: 1))
    let cursor = try anchor.cursor(in: window)
    #expect(MeasurementAnchor.resume(cursor, in: window, earliest: limited) != nil)
    #expect(MeasurementAnchor.resume(cursor, in: window, earliest: nil) == nil)
    let corrupt = HealthMeasurementCursor(anchor: Data([1, 2, 3]), predicateStart: window.start, window: window)
    #expect(MeasurementAnchor.resume(corrupt, in: window, earliest: nil) == nil)
  }
}
