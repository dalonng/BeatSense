import AAJServices
import AARFoundation
import Dependencies
import Foundation

public actor LoadSleepHistory: AsyncLaunchTask {
  public let name = "LoadSleepHistory"

  @Dependency(\.healthAuthorizationRepository) private var authorization
  @Dependency(\.sleepSummaryRepository) private var sleepSummaryRepository

  public init() {}

  public func shouldRun() async throws -> Bool {
    try Task.checkCancellation()
    return try await !authorization.needsAuthorizationRequest(for: .sleep)
  }

  public func run() async throws {
    try await sleepSummaryRepository.synchronizeHistory()
  }
}
