import AAJServices
import AAKHealthKit
import AANModels

public struct ReadTodaySleep: Sendable {
  public enum ReadError: Error {
    case needsAuthorization
  }

  private let appleHealth: AppleHealthClient
  private let sleepSummaryRepository: SleepSummaryRepository

  public init(appleHealth: AppleHealthClient, sleepSummaryRepository: SleepSummaryRepository) {
    self.appleHealth = appleHealth
    self.sleepSummaryRepository = sleepSummaryRepository
  }

  /// Returns the saved summary for today's main sleep, or nil when no main sleep is visible.
  public func callAsFunction(requestAuthorization: Bool = false) async throws -> SleepSummary? {
    if requestAuthorization {
      try await appleHealth.requestReadAuthorization(for: .sleep)
    }
    if try await appleHealth.needsAuthorizationRequest(for: .sleep) {
      throw ReadError.needsAuthorization
    }
    return try await sleepSummaryRepository.today()
  }
}
