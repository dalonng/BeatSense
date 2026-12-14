import AAJServices
import AANModels
import Dependencies

public struct ReadTodaySleep: Sendable {
  public enum ReadError: Error {
    case needsAuthorization
  }

  @Dependency(\.healthAuthorizationRepository) private var authorization
  @Dependency(\.sleepSummaryRepository) private var sleepSummaryRepository

  public init() {}

  /// Returns today's main sleep after saving its summary, or nil when no main sleep is visible.
  public func callAsFunction(requestAuthorization: Bool = false) async throws -> SleepSession? {
    if requestAuthorization {
      try await authorization.requestReadAuthorization(for: .sleep)
    }
    if try await authorization.needsAuthorizationRequest(for: .sleep) {
      throw ReadError.needsAuthorization
    }
    return try await sleepSummaryRepository.today()
  }
}
