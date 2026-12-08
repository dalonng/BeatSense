import AAJServices
import AAKHealthKit
import Foundation
import OSLog

public actor LoadSleepHistory {
  private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "BeatSense", category: "SleepHistory")

  private struct WakeDay: Equatable {
    let start: Date
    let timeZone: TimeZone

    init(now: Date = .now, calendar: Calendar = .current) {
      start = calendar.startOfDay(for: now)
      timeZone = calendar.timeZone
    }
  }

  private let appleHealth: AppleHealthClient
  private let sleepSummaryRepository: SleepSummaryRepository
  private var importedDay: WakeDay?
  private var pendingImport: Task<Void, Never>?

  public init(appleHealth: AppleHealthClient, sleepSummaryRepository: SleepSummaryRepository) {
    self.appleHealth = appleHealth
    self.sleepSummaryRepository = sleepSummaryRepository
  }

  /// All windows share one successful import per local wake day and time zone.
  public func callAsFunction() async {
    // If the originating scene cancels, another active window can finish the import.
    while let pendingImport, !Task.isCancelled {
      await pendingImport.value
    }
    guard !Task.isCancelled, importedDay != WakeDay() else {
      return
    }
    let task = Task {
      defer { pendingImport = nil }
      do {
        guard try await !appleHealth.needsAuthorizationRequest(for: .sleep) else {
          return
        }
        let now = Date.now
        let calendar = Calendar.current
        _ = try await sleepSummaryRepository.last30Days(now: now, calendar: calendar)
        importedDay = WakeDay(now: now, calendar: calendar)
      } catch is CancellationError {
        return
      } catch {
        let code = (error as NSError).code
        Self.logger.error("Could not load sleep history, code \(code, privacy: .public).")
      }
    }
    pendingImport = task
    await withTaskCancellationHandler {
      await task.value
    } onCancel: {
      task.cancel()
    }
  }
}
