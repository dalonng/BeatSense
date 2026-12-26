@testable import AAAFeatures
import AACUseCases
import AANModels
import Foundation
import Testing

struct TodayLoadPerformanceTests {
  @Test func `snapshot timing is separate from live readings`() {
    let start = ContinuousClock.now
    var load = TodayLoadPerformance(id: UUID(), trigger: .initial)
    load.record(.snapshot(.init(readings: [.heartRate: .empty], sleep: nil)))
    let summary = load.report(windowStart: start, isCurrent: true).logMessage
    #expect(summary.contains("snapshotMs="))
    #expect(summary.contains("snapshotWindowMs="))
    #expect(!summary.contains("firstResultMs="))
  }

  @Test func `first and last card results exclude preparation and trend synchronization`() async throws {
    let start = ContinuousClock.now
    var load = TodayLoadPerformance(id: UUID(), trigger: .initial)
    load.record(.readingMeasurements)
    try await Task.sleep(for: .milliseconds(3))
    for metric in TodayHealthMetric.allCases {
      load.record(.measurement(metric, .empty))
    }
    let context = HealthDateContext(now: .now, calendar: .current)
    load.record(.synchronized(Set(TodayHealthMetric.allCases), context: context))
    try await Task.sleep(for: .milliseconds(3))
    load.record(.sleep(nil, durations: []))

    let summary = load.report(windowStart: start, isCurrent: true).logMessage
    #expect(summary.contains("trigger=initial outcome=completed"))
    let fields = summary.split(separator: " ")
    func milliseconds(_ name: String) throws -> Int {
      let prefix = "\(name)Ms="
      let field = try #require(fields.first { $0.hasPrefix(prefix) })
      return try #require(Int(field.dropFirst(prefix.count)))
    }
    let first = try milliseconds("firstResult")
    let last = try milliseconds("sleep")
    let firstMetric = try #require(TodayHealthMetric.allCases.first)
    #expect(try milliseconds("ready") < first)
    #expect(try milliseconds(firstMetric.rawValue) == first)
    #expect(try abs(milliseconds("spread") - (last - first)) <= 1)
    #expect(try milliseconds("total") >= last)
    #expect(try milliseconds("window") >= milliseconds("total"))
  }

  @Test func `stopped or replaced reads do not report a completed load`() {
    let start = ContinuousClock.now
    var load = TodayLoadPerformance(id: UUID(), trigger: .revalidation)
    load.record(.readingMeasurements)
    let stopped = load.report(windowStart: start, isCurrent: true).logMessage
    #expect(stopped.contains("outcome=stopped"))
    #expect(!stopped.contains("firstResultMs"))
    #expect(!stopped.contains("spreadMs"))
    #expect(load.report(windowStart: start, isCurrent: false).logMessage.contains("outcome=superseded"))
  }

  @Test func `a metric failure is preserved without logging readings`() {
    let start = ContinuousClock.now
    var load = TodayLoadPerformance(id: UUID(), trigger: .healthChange)
    load.record(.readingMeasurements)
    load.record(.sleep(nil, durations: []))
    load.record(.measurement(.heartRate, .failed))
    load.record(.measurement(.bloodOxygen, .bloodOxygen(.init(saturation: 0.98765, date: .now))))
    let summary = load.report(windowStart: start, isCurrent: true).logMessage
    #expect(summary.contains("outcome=partialFailure"))
    #expect(summary.contains("sleepMs="))
    #expect(summary.contains("heartRateMs="))
    #expect(summary.contains("bloodOxygenMs="))
    #expect(!summary.contains("0.98765"))
  }

  @Test func `a cancelled read stays cancelled even if a card arrived`() async {
    await withTaskGroup(of: Void.self) { group in
      group.cancelAll()
      group.addTask {
        let start = ContinuousClock.now
        var load = TodayLoadPerformance(id: UUID(), trigger: .healthChange)
        load.record(.sleep(nil, durations: []))
        #expect(load.report(windowStart: start, isCurrent: true).logMessage.contains("outcome=cancelled"))
      }
    }
  }
}
