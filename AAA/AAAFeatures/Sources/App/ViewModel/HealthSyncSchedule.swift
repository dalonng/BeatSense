import AACUseCases
import AANModels
import AARFoundation
import Foundation

/// Only window activation can wait. A preview cannot supply a verified history or satisfy a change notification.
enum HealthSyncSchedule: Equatable {
  case newWindow
  case preview(HealthDateContext)
  case verified(HealthDateContext)
  case required

  var needsPreview: Bool {
    if case .newWindow = self {
      return true
    }
    return false
  }

  func reusingReadings(
    in context: HealthDateContext, snapshot: TodayHealthSnapshot?, lastSync: HealthDateContext?
  ) -> Self? {
    guard let lastSync, Self.isRecent(lastSync, in: context) else {
      return nil
    }
    switch self {
    case .newWindow:
      guard let snapshot, Self.isComplete(snapshot) else {
        return nil
      }
      return .preview(lastSync)
    case let .verified(previous), let .preview(previous):
      // Another window's more recent sync must not prolong this window's readings.
      return Self.isRecent(previous, in: context) ? self : nil
    case .required:
      return nil
    }
  }

  private static func isRecent(_ previous: HealthDateContext, in context: HealthDateContext) -> Bool {
    context.canReuseReadings(from: previous) && context.now.timeIntervalSince(previous.now) < 3600
  }

  /// Empty measurements are valid. Missing entries can mean an expired sample or a failed read.
  /// The sleep heart rate assessment requires both the sleep and heart rate reads to have succeeded.
  private static func isComplete(_ snapshot: TodayHealthSnapshot) -> Bool {
    snapshot.sleepHeartRate != nil && snapshot.readings.count == TodayHealthMetric.allCases.count
      && !snapshot.readings.values.contains(.failed)
  }

  func afterSync(
    _ request: RefreshHealthHistory.Request, context: HealthDateContext, snapshot: TodayHealthSnapshot?
  ) -> Self {
    guard let snapshot, Self.isComplete(snapshot) else {
      return .required
    }
    switch request {
    case .automatic:
      return .verified(context)
    case .changes:
      // Partial updates never extend the interval for unrelated metrics.
      switch self {
      case let .verified(cutoff), let .preview(cutoff): return .verified(cutoff)
      case .newWindow, .required: return .required
      }
    }
  }
}

extension UserDefaults {
  /// Scheduling metadata only. Access is checked independently on every activation.
  var lastHealthSync: HealthDateContext? {
    get {
      guard let data = data(forKey: Self.healthSyncKey) else {
        return nil
      }
      do {
        let stamp = try PropertyListDecoder().decode(HealthSyncStamp.self, from: data)
        return HealthDateContext(now: stamp.cutoff, calendar: stamp.calendar)
      } catch {
        AppLogging.logger(category: "HealthHistory").error("Invalid health sync timestamp. A refresh is due.")
        return nil
      }
    }
    set {
      guard let newValue else {
        removeObject(forKey: Self.healthSyncKey)
        return
      }
      do {
        let stamp = HealthSyncStamp(cutoff: newValue.now, calendar: newValue.calendar)
        try set(PropertyListEncoder().encode(stamp), forKey: Self.healthSyncKey)
      } catch {
        removeObject(forKey: Self.healthSyncKey)
        AppLogging.logger(category: "HealthHistory").error("Could not save health sync timestamp.")
      }
    }
  }

  private static let healthSyncKey = "health.lastForegroundSync.v1"

  private struct HealthSyncStamp: Codable {
    let cutoff: Date
    let calendar: Calendar
  }
}
