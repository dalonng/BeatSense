import AAKHealthKit
import AANModels
import Dependencies
import Foundation

/// Active scenes share a single registration per type. Only change identifiers
/// cross this boundary. The last scene leaving stops all HealthKit queries.
public actor HealthChangeRepository {
  public static let shared = HealthChangeRepository()
  @Dependency(\.appleHealthClient) private var appleHealth
  private var observation: Task<Void, Never>?
  private var generation = UUID()
  private var listeners: [UUID: Listener] = [:]

  private struct Listener {
    let receive: @Sendable (Set<HealthChange>) async -> Void
    let completion: CheckedContinuation<Void, any Error>
  }

  public func observe(_ receive: @escaping @Sendable (Set<HealthChange>) async -> Void) async throws {
    try Task.checkCancellation()
    let id = UUID()
    try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation { continuation in
        listeners[id] = Listener(receive: receive, completion: continuation)
        startIfNeeded()
      }
    } onCancel: {
      Task { await self.remove(id) }
    }
  }

  private func startIfNeeded() {
    guard observation == nil else {
      return
    }
    let generation = UUID()
    self.generation = generation
    observation = Task {
      do {
        try await appleHealth.observeSampleChanges { changes in
          await self.deliver(changes, generation: generation)
        }
        finish(.success(()), generation: generation)
      } catch {
        finish(.failure(error), generation: generation)
      }
    }
  }

  private func deliver(_ changes: Set<HealthChange>, generation: UUID) async {
    for id in listeners.keys {
      guard generation == self.generation, !Task.isCancelled else {
        return
      }
      await listeners[id]?.receive(changes)
    }
  }

  private func remove(_ id: UUID) {
    listeners.removeValue(forKey: id)?.completion.resume(throwing: CancellationError())
    if listeners.isEmpty {
      observation?.cancel()
      observation = nil
    }
  }

  private func finish(_ result: Result<Void, any Error>, generation: UUID) {
    guard generation == self.generation else {
      return
    }
    observation = nil
    let active = listeners.values
    listeners.removeAll()
    for listener in active {
      listener.completion.resume(with: result)
    }
  }
}
