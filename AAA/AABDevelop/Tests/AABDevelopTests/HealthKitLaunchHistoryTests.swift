@testable import AABDevelop
import AAKHealthKit
import Foundation
import Testing

struct HealthKitLaunchHistoryTests {
  @Test func `dashboard groups preserve the displayed total and sort the most frequent requests first`() throws {
    let counter = HealthKitLaunchCounter()
    let probe = HealthKitRequest(operation: .visibilityProbe, target: .history)
    let samples = HealthKitRequest.$reasonForRead.withValue(.initialSync) {
      HealthKitRequest(operation: .samples, target: .sleep)
    }
    let page = HealthKitRequest.$reasonForRead.withValue(.initialSync) {
      HealthKitRequest(operation: .anchoredPage, target: .heartRate)
    }
    for request in [probe, samples, page, page] {
      counter.record(request)
    }
    counter.finishStartup()
    counter.record(probe)
    let report = counter.snapshot()
    let startup = HealthKitRequestGroup.groups(in: report.startup)
    #expect(startup.map(\.reason) == [.initialSync, .accessCheck])
    #expect(startup.map(\.total) == [3, 1])
    let first = try #require(startup.first)
    #expect(first.requests.map(\.key) == [page, samples])
    #expect(first.requests.map(\.value) == [2, 1])
    let session = HealthKitRequestGroup.groups(in: report.all)
    #expect(session.map(\.total) == [3, 2])
    #expect(session.reduce(0) { $0 + $1.total } == report.all.values.reduce(0, +))
    #expect(HealthKitRequestGroup.groups(in: [:]).isEmpty)
  }

  @Test func `only the first startup completion freezes the launch counts`() {
    let counter = HealthKitLaunchCounter()
    let probe = HealthKitRequest(operation: .visibilityProbe, target: .history)
    let observer = HealthKitRequest(operation: .observer, target: .sleep)
    counter.record(probe)
    counter.record(probe)
    counter.finishStartup()
    let startup = counter.snapshot()

    counter.record(probe)
    counter.finishStartup()
    counter.record(observer)
    let current = counter.snapshot()

    #expect(current.id == startup.id)
    #expect(startup.startup == [probe: 2])
    #expect(startup.subsequent.isEmpty)
    #expect(current.startup == startup.startup)
    #expect(current.subsequent == [probe: 1, observer: 1])
    #expect(current.all == [probe: 3, observer: 1])
  }

  @Test func `parallel requests with the same operation and target retain separate reasons`() async {
    let counter = HealthKitLaunchCounter()
    let reasons: [HealthKitRequest.Reason] = [.initialSync, .backfill]
    await withTaskGroup(of: Void.self) { group in
      for reason in reasons {
        for _ in 0 ..< 4 {
          group.addTask {
            HealthKitRequest.$reasonForRead.withValue(reason) {
              for _ in 0 ..< 100 {
                counter.record(HealthKitRequest(operation: .samples, target: .sleep))
              }
            }
          }
        }
      }
    }

    let counts = counter.snapshot().startup
    #expect(counts.count == reasons.count)
    for reason in reasons {
      let request = HealthKitRequest.$reasonForRead.withValue(reason) {
        HealthKitRequest(operation: .samples, target: .sleep)
      }
      #expect(request.reason == reason)
      #expect(counts[request] == 400)
    }
  }

  @Test func `the archive replaces a launch and preserves the latest twenty reports across encoding`() throws {
    var archive = HealthKitLaunchArchive()
    let launches = (0 ..< 22).map { _ in HealthKitLaunchCounter() }
    for launch in launches {
      archive.update(launch.snapshot())
    }
    let retainedIDs = launches.suffix(20).reversed().map { $0.snapshot().id }
    #expect(archive.reports.map(\.id) == retainedIDs)

    let launch = launches[5]
    launch.record(HealthKitRequest(operation: .authorizationStatus, target: .history))
    launch.finishStartup()
    launch.record(HealthKitRequest(operation: .observer, target: .heartRate))
    let updated = launch.snapshot()
    archive.update(updated)
    #expect(archive.reports.map(\.id) == [updated.id] + retainedIDs.filter { $0 != updated.id })
    #expect(archive.reports.first == updated)

    let encoded = try PropertyListEncoder().encode(archive)
    let restored = try PropertyListDecoder().decode(HealthKitLaunchArchive.self, from: encoded)
    #expect(restored.reports == archive.reports)
  }
}
