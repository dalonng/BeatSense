import AAKHealthKit
import Foundation
import Observation
import OSLog
import Synchronization

struct HealthKitLaunchReport: Identifiable, Codable, Equatable, Sendable {
  let id: UUID
  let startedAt: Date
  var startup: [HealthKitRequest: Int] = [:]
  var subsequent: [HealthKitRequest: Int] = [:]

  var all: [HealthKitRequest: Int] {
    startup.merging(subsequent, uniquingKeysWith: +)
  }
}

/// A shared import can serve multiple windows. Count the actual call in the process that submits it.
final class HealthKitLaunchCounter: Sendable {
  private struct State {
    var report = HealthKitLaunchReport(id: UUID(), startedAt: .now)
    var isStarting = true
  }

  private let state = Mutex(State())
  /// Coalesce only wakeups. The counters advance synchronously, even during a burst of series queries.
  let updates = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))

  func record(_ request: HealthKitRequest) {
    state.withLock { state in
      if state.isStarting {
        state.report.startup[request, default: 0] += 1
      } else {
        state.report.subsequent[request, default: 0] += 1
      }
    }
    updates.continuation.yield()
  }

  func finishStartup() {
    state.withLock { $0.isStarting = false }
  }

  func snapshot() -> HealthKitLaunchReport {
    state.withLock { $0.report }
  }
}

struct HealthKitLaunchArchive: Codable, Sendable {
  private static let file = URL.cachesDirectory.appending(path: "HealthKitRequestCounts-v1.plist")
  private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "BeatSense", category: "RequestCounts")
  private(set) var reports: [HealthKitLaunchReport] = []

  mutating func update(_ report: HealthKitLaunchReport) {
    // Process order survives clock corrections. A foreground activation keeps the same launch ID.
    reports.removeAll { $0.id == report.id }
    reports.insert(report, at: 0)
    reports = Array(reports.prefix(20))
  }

  @concurrent static func load() async -> Self {
    do {
      return try PropertyListDecoder().decode(Self.self, from: Data(contentsOf: file))
    } catch CocoaError.fileReadNoSuchFile {
      return Self()
    } catch {
      logger.error("Request count cache unavailable, code \((error as NSError).code).")
      return Self()
    }
  }

  @concurrent func save() async {
    do {
      let data = try PropertyListEncoder().encode(self)
      try data.write(to: Self.file, options: [.atomic, .completeFileProtection])
    } catch {
      Self.logger.error("Request count cache write failed, code \((error as NSError).code).")
    }
  }
}

@MainActor
@Observable
public final class HealthKitLaunchHistory {
  public typealias Reason = HealthKitRequest.Reason
  public static let shared = HealthKitLaunchHistory()
  private(set) var reports: [HealthKitLaunchReport] = []
  private let counter = HealthKitLaunchCounter()
  @ObservationIgnored private var publication: Task<Void, Never>?

  private init() {}

  /// Installed at process bootstrap, before access checks and independent of dashboard visibility.
  public func start() {
    guard publication == nil else {
      return
    }
    let counter = counter
    HealthKitRequest.startRecording { counter.record($0) }
    counter.updates.continuation.yield()
    // One process-lifetime consumer serializes writes without making HealthKit wait for disk or UI.
    publication = Task { [weak self] in
      var archive = await HealthKitLaunchArchive.load()
      for await _ in counter.updates.stream {
        guard !Task.isCancelled, let self else {
          return
        }
        archive.update(counter.snapshot())
        reports = archive.reports
        await archive.save()
        do {
          try await Task.sleep(for: .milliseconds(250))
        } catch {
          return
        }
      }
    }
  }

  public func finishStartup() {
    counter.finishStartup()
  }

  public static func withReason<Value>(
    _ reason: Reason, operation: @MainActor () async throws -> Value
  ) async rethrows -> Value {
    try await HealthKitRequest.$reasonForRead.withValue(reason, operation: operation)
  }
}
