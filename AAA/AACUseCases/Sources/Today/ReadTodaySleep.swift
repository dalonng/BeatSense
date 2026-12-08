import AAJServices
import AAKHealthKit
import AANModels
import Dependencies

public struct ReadTodaySleep: Sendable {
  public enum ReadError: Error {
    case needsAuthorization
  }

  @Dependency(\.appleHealthClient) private var appleHealth
  @Dependency(\.sleepSummaryRepository) private var sleepSummaryRepository

  public init() {}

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
