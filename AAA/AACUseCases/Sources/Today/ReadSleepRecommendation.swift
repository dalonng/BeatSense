import AAJServices
import AANModels
import AARFoundation
import Dependencies
import Foundation

/// Age is optional. Neither a missing birthday nor an error should interrupt sleep synchronization.
public struct ReadSleepRecommendation: Sendable {
  public enum Result: Equatable, Sendable {
    case matched(SleepDurationRecommendation)
    case ageUnavailable
    case needsAuthorization
    case failed

    public func recommendation(in recommendations: SleepDurationRecommendations) -> SleepDurationRecommendation {
      switch self {
      case let .matched(range): range
      case .ageUnavailable, .needsAuthorization, .failed: recommendations.adult
      }
    }

    public var usesAdultDefault: Bool {
      if case .matched = self {
        return false
      }
      return true
    }
  }

  @Dependency(\.healthAuthorizationRepository) private var authorization
  @Dependency(\.sleepSummaryRepository) private var sleep

  public init() {}

  public func callAsFunction(
    recommendations: SleepDurationRecommendations, context: HealthDateContext, requestAccess: Bool = false
  ) async -> Result {
    do {
      if requestAccess {
        try await authorization.requestReadAuthorization(for: .dateOfBirth)
      }
      if try await authorization.needsAuthorizationRequest(for: .dateOfBirth) {
        return .needsAuthorization
      }
      guard let months = try await sleep.ageInMonths(asOf: context.now, timeZone: context.calendar.timeZone),
            let range = recommendations.matching(ageInMonths: months)
      else {
        return .ageUnavailable
      }
      return .matched(range)
    } catch is CancellationError {
      return .needsAuthorization
    } catch {
      AppLogging.logger(category: "HealthHistory")
        .error("Sleep recommendation unavailable, code \((error as NSError).code).")
      return .failed
    }
  }
}
