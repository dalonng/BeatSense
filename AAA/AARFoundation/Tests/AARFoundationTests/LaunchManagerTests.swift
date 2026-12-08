import AARFoundation
import Observation
import Testing

@MainActor
struct LaunchManagerTests {
  @Test func `synchronous setup finishes in order and only the first window starts asynchronous work`() async throws {
    let record = LaunchRecord()
    let syncTasks = ["logging", "configuration"].map { name in
      SyncTask(name: name) { record.events.append(name) }
    }
    let manager = LaunchManager(syncTasks: syncTasks)
    #expect(record.events == ["logging", "configuration"])

    let task = AsyncTask(name: "import") { record.events.append("import") }
    manager.register(task)
    manager.recheck(AsyncTask.self)
    #expect(manager.start())
    #expect(!manager.start())
    try await waitUntil { record.events.contains("import") }
    #expect(record.events == ["logging", "configuration", "import"])
    #expect(!manager.start())
  }

  @Test func `the first window consumes startup even with no registered tasks`() {
    let manager = LaunchManager(syncTasks: [])
    #expect(manager.start())
    #expect(!manager.start())
  }

  @Test func `an explicit recheck runs previously skipped tasks of the requested type`() async throws {
    let record = LaunchRecord()
    let manager = LaunchManager(syncTasks: [])
    for name in ["sleep", "history"] {
      manager.register(ConditionalTask(name: name) {
        record.events.append("check " + name)
        return record.canFinish
      } perform: {
        record.events.append("run " + name)
      })
    }
    manager.register(AsyncTask(name: "other") { record.events.append("other") })
    manager.start()
    try await waitUntil { record.events.count >= 3 }
    #expect(record.events.sorted() == ["check history", "check sleep", "other"])
    record.canFinish = true
    manager.recheck(ConditionalTask.self)
    try await waitUntil { record.events.contains("run sleep") && record.events.contains("run history") }
    #expect(record.events.sorted() == [
      "check history",
      "check history",
      "check sleep",
      "check sleep",
      "other",
      "run history",
      "run sleep",
    ])
    #expect(!manager.start())
  }

  @Test func `requests during a run coalesce and reevaluate eligibility after it finishes`() async throws {
    let record = LaunchRecord()
    let manager = LaunchManager(syncTasks: [])
    manager.register(ConditionalTask(name: "import") {
      record.events.append("check")
      return !record.events.contains("finished")
    } perform: {
      record.events.append("started")
      try await waitUntil { record.canFinish }
      record.events.append("finished")
    })
    manager.start()
    defer { record.canFinish = true }
    try await waitUntil { record.events.contains("started") }
    for _ in 0 ..< 10 {
      manager.recheck(ConditionalTask.self)
    }
    record.canFinish = true
    try await waitUntil { record.events.count >= 4 }
    #expect(record.events == ["check", "started", "finished", "check"])
    #expect(!manager.start())
  }

  @Test func `an eligibility error skips the run and a later request can recover`() async throws {
    let record = LaunchRecord()
    let manager = LaunchManager(syncTasks: [])
    manager.register(ConditionalTask(name: "import") {
      record.events.append("check")
      guard record.canFinish else {
        throw LaunchFailure()
      }
      return true
    } perform: {
      record.events.append("run")
    })
    manager.register(AsyncTask(name: "other") { record.events.append("other") })
    manager.start()
    try await waitUntil { record.events.contains("check") && record.events.contains("other") }
    #expect(record.events.sorted() == ["check", "other"])
    record.canFinish = true
    manager.recheck(ConditionalTask.self)
    try await waitUntil { record.events.contains("run") }
    #expect(record.events.sorted() == ["check", "check", "other", "run"])
    #expect(!manager.start())
  }

  @Test func `releasing the manager cancels active work`() async throws {
    let record = LaunchRecord()
    let (hold, release) = AsyncStream<Void>.makeStream()
    defer { release.finish() }
    var manager: LaunchManager? = LaunchManager(syncTasks: [])
    manager?.register(AsyncTask(name: "import") {
      record.events.append("started")
      for await _ in hold {}
      if Task.isCancelled {
        record.events.append("cancelled")
      }
    })
    manager?.start()
    try await waitUntil { record.events.contains("started") }
    manager = nil
    try await waitUntil { record.events.contains("cancelled") }
  }

  @Test func `at most four tasks run concurrently and remaining work finishes after a failure`() async throws {
    let record = LaunchRecord()
    let tasks = (0 ..< 7).map { index in
      AsyncTask(name: "task-\(index)") {
        record.running += 1
        record.peak = max(record.peak, record.running)
        defer {
          record.running -= 1
          record.finished += 1
        }
        try await waitUntil { record.canFinish }
        if index == 0 {
          throw LaunchFailure()
        }
        try Task.checkCancellation()
        record.events.append(String(index))
      }
    }

    let manager = LaunchManager(syncTasks: [])
    for task in tasks {
      manager.register(task)
    }
    #expect(manager.start())
    defer { record.canFinish = true }
    try await waitUntil { record.running >= 4 }
    record.canFinish = true
    try await waitUntil { record.finished == tasks.count }
    #expect(record.peak == 4)
    #expect(record.events.sorted() == ["1", "2", "3", "4", "5", "6"])
    #expect(!manager.start())
  }
}

@MainActor
@Observable
private final class LaunchRecord {
  var events: [String] = []
  var running = 0
  var peak = 0
  var finished = 0
  var canFinish = false
}

@MainActor
private func waitUntil(_ condition: @escaping @MainActor @Sendable () -> Bool) async throws {
  let observations = Observations { condition() }
  try await withThrowingTaskGroup(of: Void.self) { group in
    group.addTask {
      for await satisfied in observations where satisfied {
        return
      }
      throw CancellationError()
    }
    group.addTask {
      try await Task.sleep(for: .seconds(5))
      throw WaitTimedOut()
    }
    defer { group.cancelAll() }
    try await group.next()
  }
}

private struct LaunchFailure: Error {}
private struct WaitTimedOut: Error {}

private struct SyncTask: SyncLaunchTask {
  let name: String
  let perform: @MainActor () -> Void

  func run() {
    perform()
  }
}

private struct AsyncTask: AsyncLaunchTask {
  let name: String
  let perform: @MainActor @Sendable () async throws -> Void

  func run() async throws {
    try await perform()
  }
}

private struct ConditionalTask: AsyncLaunchTask {
  let name: String
  let condition: @MainActor @Sendable () throws -> Bool
  let perform: @MainActor @Sendable () async throws -> Void

  func shouldRun() async throws -> Bool {
    try await condition()
  }

  func run() async throws {
    try await perform()
  }
}
