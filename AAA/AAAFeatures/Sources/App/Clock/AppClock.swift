import AACUseCases
import Foundation
import Observation
import UIKit

/// One clock per window. Only a change of local day, calendar, zone or a rollback invalidates views.
@MainActor
@Observable
final class AppClock {
  private(set) var day: HealthDateContext.Day
  private(set) var revision = UUID()
  @ObservationIgnored private var lastSample: HealthDateContext
  @ObservationIgnored var onChange: (@MainActor () -> Void)?

  init() {
    let initial = Self.sample()
    day = initial.day
    lastSample = initial
  }

  /// Sample once for a new read. Any invalidation runs synchronously before the caller gets its cutoff.
  func captureContext() -> HealthDateContext {
    let context = Self.sample()
    reconcile(context)
    return context
  }

  /// Check the window without starting a read. Returns true if the previous revision was invalidated.
  @discardableResult
  func reconcile(_ context: HealthDateContext = AppClock.sample()) -> Bool {
    let previous = lastSample
    lastSample = context
    guard !context.canReuseReadings(from: previous) else {
      return false
    }
    day = context.day
    revision = UUID()
    onChange?()
    return true
  }

  private static func sample() -> HealthDateContext {
    HealthDateContext(now: .now, calendar: .current)
  }

  /// The active scene task owns both the observers and a single, non-repeating local midnight alarm.
  func observeChanges() async {
    guard !Task.isCancelled else {
      return
    }
    let center = NotificationCenter.default
    let (signals, continuation) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
    let tokens = [
      center.addObserver(of: Calendar.self, for: .calendarDayChanged) { _ in continuation.yield() },
      center.addObserver(of: TimeZone.self, for: .systemTimeZoneDidChange) { _ in continuation.yield() },
      center.addObserver(of: Date.self, for: .systemClockDidChange) { _ in continuation.yield() },
      center.addObserver(of: Locale.self, for: .currentLocaleDidChange) { _ in continuation.yield() },
      center.addObserver(of: UIApplication.self, for: .significantTimeChange) { _ in continuation.yield() },
    ]
    var midnight: Timer?
    defer {
      midnight?.invalidate()
      for token in tokens {
        center.removeObserver(token)
      }
      continuation.finish()
    }

    // Close the gap between activation and observer registration. Signals only request a fresh sample.
    continuation.yield()
    for await _ in signals {
      guard !Task.isCancelled else {
        return
      }
      midnight?.invalidate()
      reconcile()
      guard let end = day.interval?.end else {
        continue
      }
      let timer = Timer(fire: end, interval: 0, repeats: false) { _ in continuation.yield() }
      RunLoop.main.add(timer, forMode: .common)
      midnight = timer
    }
  }
}
