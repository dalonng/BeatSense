@MainActor
public protocol SyncLaunchTask {
  /// A fixed diagnostic label that is safe to include in logs.
  var name: String { get }
  func run()
}

public protocol AsyncLaunchTask: Sendable {
  /// A fixed diagnostic label that is safe to include in logs.
  var name: String { get }

  /// Evaluated before each run, including explicit rechecks after launch.
  func shouldRun() async throws -> Bool

  /// Runs independently of the other tasks in the batch when eligible.
  func run() async throws
}

public extension AsyncLaunchTask {
  func shouldRun() async throws -> Bool {
    true
  }
}
