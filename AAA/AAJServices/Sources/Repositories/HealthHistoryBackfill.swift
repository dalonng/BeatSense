import AANModels
import Foundation
import OSLog

/// One utility task per process, yielding between durable pages. A large heart rate
/// history must not starve other types or hold up the foreground refresh.
actor HealthHistoryBackfill {
  static let shared = HealthHistoryBackfill()
  private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "BeatSense", category: "HealthHistory")

  struct Job: Sendable {
    let type: HealthChange
    var allowRestart = true
    let readPage: @Sendable (_ allowRestart: Bool) async throws -> Bool
  }

  private var queue: [Job] = []
  private var worker: Task<Void, Never>?

  deinit {
    worker?.cancel()
  }

  func schedule(_ job: Job) {
    if let index = queue.firstIndex(where: { $0.type == job.type }) {
      queue[index] = job
    } else {
      queue.append(job)
    }
    guard worker == nil else {
      return
    }
    worker = Task(priority: .utility) { [weak self] in
      while !Task.isCancelled, let job = await self?.next() {
        do {
          if try await job.readPage(job.allowRestart) {
            await self?.resume(job)
          }
        } catch {
          // A failed type retains its last checkpoint. Activation or its next observer event retries it.
          if !Task.isCancelled {
            Self.logger
              .error("Older history page failed for \(String(describing: job.type)), code \((error as NSError).code).")
          }
        }
        await Task.yield()
      }
    }
  }

  private func next() -> Job? {
    guard !queue.isEmpty else {
      worker = nil
      return nil
    }
    return queue.removeFirst()
  }

  private func resume(_ job: Job) {
    // A newer foreground check supersedes an older cutoff, including across a time zone change.
    if !queue.contains(where: { $0.type == job.type }) {
      var continuation = job
      continuation.allowRestart = false
      queue.append(continuation)
    }
  }
}
