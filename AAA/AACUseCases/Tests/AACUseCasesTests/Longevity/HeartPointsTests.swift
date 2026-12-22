@testable import AACUseCases
import AANModels
import Foundation
import Testing

struct HeartPointsTests {
  private let start = Date(timeIntervalSinceReferenceDate: 0)
  private var calendar: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    return calendar
  }

  @Test func `MET thresholds apply to fractional minutes inside the half-open query window`() throws {
    let interval = DateInterval(start: start, duration: 105)
    let samples = [
      effort(-60, 0, 8), effort(-30, 30, 3), effort(30, 60, 2.99),
      effort(60, 90, 5.99), effort(90, 150, 6), effort(105, 150, 7),
    ]
    let points = try HeartPoints.daily(from: samples, in: interval, calendar: calendar)
    #expect(points == [start: 1.5])
  }

  @Test func `overlapping and duplicate readings only earn the highest observed rate`() throws {
    let interval = DateInterval(start: start, duration: 300)
    let samples = [
      effort(60, 240, 7), effort(0, 300, 3), effort(0, 300, 3), effort(120, 135, 8), effort(180, 300, 6),
    ]
    let points = try HeartPoints.daily(from: samples, in: interval, calendar: calendar)
    #expect(points == [start: 9])
  }

  @Test func `light activity is observed while missing or invalid days stay absent`() throws {
    let interval = DateInterval(start: start, duration: 3 * 86400)
    let samples = [
      effort(0, 60, 1.5), effort(86400, 86600, .nan), effort(86400, 86500, .infinity),
      effort(86400, 86500, 0), effort(86400, 86400, 8),
    ]
    let points = try HeartPoints.daily(from: samples, in: interval, calendar: calendar)
    #expect(points == [start: 0])
  }

  @Test(arguments: [("2026-03-08T05:00:00Z", 23), ("2026-11-01T04:00:00Z", 25)])
  func `a sample spanning local midnight uses elapsed time through clock changes`(
    midnight: String, hours: Int
  ) throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
    let day = try Date(midnight, strategy: .iso8601)
    let next = day.addingTimeInterval(Double(hours) * 3600)
    let interval = DateInterval(start: day.addingTimeInterval(-60), end: next.addingTimeInterval(60))
    let previous = calendar.startOfDay(for: interval.start)
    let samples = [
      PhysicalEffortSample(interval: interval, mets: 3),
      PhysicalEffortSample(interval: DateInterval(start: day.addingTimeInterval(-30), duration: 60), mets: 7),
    ]
    let points = try HeartPoints.daily(from: samples, in: interval, calendar: calendar)
    #expect(points == [previous: 1.5, day: Double(hours * 60) + 0.5, next: 1])
  }

  @Test func `a cancelled projection returns no partial score`() async {
    let interval = DateInterval(start: start, duration: 60)
    await withTaskGroup(of: Void.self) { group in
      group.cancelAll()
      group.addTask {
        #expect(throws: CancellationError.self) {
          try HeartPoints.daily(from: [], in: interval, calendar: .current)
        }
      }
    }
  }

  private func effort(_ first: TimeInterval, _ last: TimeInterval, _ mets: Double) -> PhysicalEffortSample {
    PhysicalEffortSample(
      interval: DateInterval(start: start.addingTimeInterval(first), end: start.addingTimeInterval(last)),
      mets: mets
    )
  }
}
