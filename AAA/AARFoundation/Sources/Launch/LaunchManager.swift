import Foundation
import Logging

@MainActor
public final class LaunchManager {
  private nonisolated static let logger: Logger = AppLogging.logger(category: "Launch")
  private var tasks: [any AsyncLaunchTask] = []
  private var pending = IndexSet()
  private var hasStarted = false
  private var backgroundTask: Task<Void, Never>?

  /// Completes ordered setup before the caller constructs its app dependencies.
  public init(syncTasks: [any SyncLaunchTask]) {
    for task in syncTasks {
      let duration = ContinuousClock().measure { task.run() }
      Self.logger.debug("Sync task \(task.name) finished in \(duration.formatted(.units(allowed: [.milliseconds]))).")
    }
  }

  deinit {
    backgroundTask?.cancel()
  }

  /// Register each task during app assembly, before the first window starts the batch.
  public func register(_ task: any AsyncLaunchTask) {
    guard !hasStarted else {
      Self.logger.error("Registration after launch was ignored for \(task.name).")
      return
    }
    tasks.append(task)
  }

  /// Returns true to the first caller. All windows share the app-owned scheduler.
  @discardableResult public func start() -> Bool {
    guard !hasStarted else {
      return false
    }
    hasStarted = true
    pending = IndexSet(integersIn: tasks.indices)
    schedulePendingTasks()
    return true
  }

  /// Requests one more eligibility check for each matching registration. Before launch, start covers the request.
  public func recheck<T: AsyncLaunchTask>(_: T.Type) {
    guard hasStarted else {
      return
    }
    for (index, task) in tasks.enumerated() where task is T {
      pending.insert(index)
    }
    schedulePendingTasks()
  }

  private func schedulePendingTasks() {
    guard backgroundTask == nil, !pending.isEmpty else {
      return
    }
    // Keep only the active batch alive across await so releasing the manager can cancel it.
    backgroundTask = Task(priority: .utility) { [weak self] in
      while !Task.isCancelled, let batch = self?.nextBatch() {
        await Self.execute(batch)
      }
    }
  }

  private func nextBatch() -> [any AsyncLaunchTask]? {
    guard !pending.isEmpty else {
      backgroundTask = nil
      return nil
    }
    let batch = pending.map { tasks[$0] }
    pending.removeAll()
    return batch
  }

  private nonisolated static func execute(_ tasks: [any AsyncLaunchTask]) async {
    await withTaskGroup(of: Void.self) { group in
      let maxConcurrentTasks = 4
      for (index, task) in tasks.enumerated() {
        if index >= maxConcurrentTasks {
          await group.next()
        }
        let added = group.addTaskUnlessCancelled {
          do {
            try Task.checkCancellation()
            let checkStart = ContinuousClock.now
            let shouldRun = try await task.shouldRun()
            let eligibility = checkStart.duration(to: .now).formatted(.units(allowed: [.milliseconds]))
            guard shouldRun else {
              logger.debug("Skipped async task \(task.name) after \(eligibility) eligibility check.")
              return
            }
            try Task.checkCancellation()
            logger.debug("Starting async task \(task.name) after \(eligibility) eligibility check.")
            let duration = try await ContinuousClock().measure { try await task.run() }
            logger.debug("Async task \(task.name) finished in \(duration.formatted(.units(allowed: [.milliseconds]))).")
          } catch {
            if !Task.isCancelled {
              logger.error("Async task \(task.name) failed with code \((error as NSError).code).")
            }
          }
        }
        guard added else {
          break
        }
      }
    }
    if Task.isCancelled {
      logger.debug("Async startup cancelled.")
    }
  }
}
