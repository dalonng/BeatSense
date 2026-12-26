import Synchronization

/// Identifies an attempted system call. Never capture samples, predicates, results or errors.
public struct HealthKitRequest: Hashable, Codable, Sendable {
  public enum Reason: String, Codable, CaseIterable, Sendable {
    case accessCheck, authorization, initialSync, revalidation, healthChange
    case observation, sleepRecommendation, backfill, longevity, other
  }

  public enum Operation: String, Codable, CaseIterable, Sendable {
    case authorizationStatus, authorizationRequest, authorizedBoundary, permittedBoundary
    case visibilityProbe, observer, anchoredPage, samples, quantitySeries
    case dateOfBirth, biologicalSex, latestHeartRate
  }

  public enum Target: String, Codable, CaseIterable, Sendable {
    case heartRate, restingHeartRate, heartRateVariability, bloodOxygen, respiratoryRate, vo2Max
    case sleep, physicalEffort, dateOfBirth, biologicalSex, measurements, history, longevityProfile, all
  }

  public let reason: Reason
  public let operation: Operation
  public let target: Target

  /// Inherited by child queries and by the task that actually starts a shared import.
  @TaskLocal public static var reasonForRead: Reason = .other
  private static let handler = Mutex<(@Sendable (HealthKitRequest) -> Void)?>(nil)

  /// Only the development dashboard installs a process-wide consumer, before the first scene opens.
  public static func startRecording(_ receive: @escaping @Sendable (HealthKitRequest) -> Void) {
    handler.withLock { $0 = receive }
  }

  static func record(_ operation: Operation, target: @autoclosure () -> Target) {
    guard let receive = handler.withLock({ $0 }) else {
      return
    }
    receive(HealthKitRequest(operation: operation, target: target()))
  }

  public init(operation: Operation, target: Target) {
    self.operation = operation
    self.target = target
    reason = switch (operation, Self.reasonForRead) {
    case (.authorizationRequest, _): .authorization
    case (.observer, _): .observation
    case (.authorizationStatus, .other), (.authorizedBoundary, .other), (.visibilityProbe, .other): .accessCheck
    case let (_, reason): reason
    }
  }
}
