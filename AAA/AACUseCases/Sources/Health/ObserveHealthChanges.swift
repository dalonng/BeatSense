import AAJServices
import AANModels
import AARFoundation
import Foundation

public struct ObserveHealthChanges: Sendable {
  public init() {}

  public func callAsFunction(_ receive: @escaping @MainActor @Sendable (Set<HealthChange>) -> Void) async {
    do {
      try await HealthChangeRepository.shared.observe { changes in
        await receive(changes)
      }
    } catch {
      if !Task.isCancelled {
        AppLogging.logger(category: "HealthHistory")
          .error("Health observation failed with code \((error as NSError).code).")
      }
    }
  }
}
