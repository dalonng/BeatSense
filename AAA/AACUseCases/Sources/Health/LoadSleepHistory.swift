import AAJServices
import AARFoundation
import Dependencies
import Foundation

public actor LoadSleepHistory: AsyncLaunchTask {
  public let name = "LoadSleepHistory"

  private struct WakeDay: Equatable {
    let start: Date
    let timeZone: TimeZone

    init(now: Date = .now, calendar: Calendar = .current) {
      start = calendar.startOfDay(for: now)
      timeZone = calendar.timeZone
    }
  }

  @Dependency(\.healthAuthorizationRepository) private var authorization
  @Dependency(\.sleepSummaryRepository) private var sleepSummaryRepository
  private var importedDay: WakeDay?

  public init() {}

  public func shouldRun() async throws -> Bool {
    try Task.checkCancellation()
    guard importedDay != WakeDay(), try await !sleepSummaryRepository.hasThirtyDaysOfSleepHistory() else {
      return false
    }
    return try await !authorization.needsAuthorizationRequest(for: .sleep)
  }

  public func run() async throws {
    let now = Date.now
    let calendar = Calendar.current
    _ = try await sleepSummaryRepository.last30Days(now: now, calendar: calendar)
    importedDay = WakeDay(now: now, calendar: calendar)
  }
}
