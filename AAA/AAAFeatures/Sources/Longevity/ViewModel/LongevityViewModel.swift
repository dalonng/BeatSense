import AACUseCases
import AANModels
import AARFoundation
import Foundation
import Observation

/// Only aggregate results live in the window. Switching tabs doesn't restart a completed read.
@MainActor
@Observable
final class LongevityViewModel {
  typealias Section = ReadLongevity.Section

  private let clock: AppClock
  private let read = ReadLongevity()
  private(set) var pending = Dictionary(uniqueKeysWithValues: Section.allCases.map { ($0, UUID()) })
  private(set) var checkingCache = Set(Section.allCases)
  private(set) var age: ReadLongevity.Age?
  private(set) var source: URL?
  private(set) var sleep: ReadLongevity.Trend?
  private(set) var regularity: ReadLongevity.Trend?
  private(set) var heartPoints: ReadLongevity.Trend?
  private(set) var restingHeartRate: ReadLongevity.Trend?
  private(set) var fitness: ReadLongevity.Trend?
  private(set) var effortObservationID: UUID?
  @ObservationIgnored private var generation = UUID()
  @ObservationIgnored private var needsEffortFollowUp = false

  init(clock: AppClock) {
    self.clock = clock
  }

  func reset() {
    generation = UUID()
    checkingCache = Set(Section.allCases)
    age = nil
    source = nil
    sleep = nil
    regularity = nil
    heartPoints = nil
    restingHeartRate = nil
    fitness = nil
    effortObservationID = nil
    needsEffortFollowUp = false
    for section in Section.allCases {
      pending[section] = UUID()
    }
  }

  func invalidate(_ changes: Set<HealthChange>) {
    for change in changes {
      switch change {
      case .sleep: pending[.sleep] = UUID()
      case .measurement(.restingHeartRate): pending[.restingHeartRate] = UUID()
      case .measurement(.vo2Max): pending[.fitness] = UUID()
      default: break
      }
    }
  }

  func retry(_ section: Section) {
    pending[section] = UUID()
  }

  func requestAccess(_ access: ReadLongevity.Access) async {
    let section: Section = access == .profile ? .fitness : .heartPoints
    // Presenting Health can suspend the window. A newer activation owns its own passive check.
    let generation = generation
    guard pending[section] == nil, !Task.isCancelled else {
      return
    }
    do {
      try await read.request(access)
    } catch is CancellationError {
      return
    } catch {
      guard generation == self.generation, pending[section] == nil, !Task.isCancelled else {
        return
      }
      logFailure(error)
      switch access {
      case .profile: age = .failed
      case .effort: heartPoints = .failed
      }
      return
    }
    guard generation == self.generation, !Task.isCancelled else {
      return
    }
    switch access {
    case .profile: age = nil
    case .effort:
      heartPoints = nil
      checkingCache.insert(.heartPoints)
    }
    pending[section] = UUID()
  }

  func observeEffort(id: UUID) async {
    await read.observeEffort { [self] in
      guard id == effortObservationID, !Task.isCancelled else {
        return
      }
      receiveEffortChange()
    }
    if effortObservationID == id {
      effortObservationID = nil
    }
  }

  func receiveEffortChange() {
    if pending[.heartPoints] == nil {
      pending[.heartPoints] = UUID()
    } else {
      // Keep the current task alive and coalesce changes into one follow-up read.
      needsEffortFollowUp = true
    }
  }

  func load(_ section: Section, id: UUID) async {
    let context = clock.captureContext()
    guard pending[section] == id, !Task.isCancelled else {
      return
    }
    if section == .heartPoints {
      if effortObservationID == nil {
        effortObservationID = UUID()
      }
      // This read already covers notifications delivered before the task started.
      needsEffortFollowUp = false
    }
    do {
      let result = if checkingCache.contains(section) {
        try await read(section, context: context) { [self] preview in
          clock.reconcile()
          applyPreview(preview, for: section, id: id)
        }
      } else {
        try await read(section, context: context)
      }
      clock.reconcile()
      apply(result, id: id)
    } catch {
      clock.reconcile()
      guard pending[section] == id, !Task.isCancelled else {
        return
      }
      logFailure(error)
      switch section {
      case .fitness: apply(.fitness(.failed, age: .failed, source: source), id: id)
      case .sleep: apply(.sleep(.failed, regularity: .failed), id: id)
      case .restingHeartRate: apply(.restingHeartRate(.failed), id: id)
      case .heartPoints: apply(.heartPoints(.failed), id: id)
      }
    }
  }

  func applyPreview(_ preview: ReadLongevity.Update?, for section: Section, id: UUID) {
    guard !Task.isCancelled, pending[section] == id, checkingCache.contains(section),
          preview == nil || preview?.section == section
    else {
      return
    }
    // Leave the task identity intact until HealthKit has reconciled this window.
    checkingCache.remove(section)
    if let preview {
      display(preview)
    }
  }

  func apply(_ update: ReadLongevity.Update, id: UUID) {
    let section = update.section
    guard !Task.isCancelled, pending[section] == id else {
      return
    }
    checkingCache.remove(section)
    if case .heartPoints(.needsAuthorization) = update {
      effortObservationID = nil
      needsEffortFollowUp = false
    }
    if section == .heartPoints, needsEffortFollowUp {
      needsEffortFollowUp = false
      pending[section] = UUID()
    } else {
      pending[section] = nil
    }
    display(update)
  }

  private func display(_ update: ReadLongevity.Update) {
    switch update {
    case let .fitness(trend, age, source):
      fitness = trend
      self.age = age
      self.source = source
    case let .sleep(duration, regularity):
      sleep = duration
      self.regularity = regularity
    case let .restingHeartRate(trend):
      restingHeartRate = trend
    case let .heartPoints(trend):
      heartPoints = trend
    }
  }

  private func logFailure(_ error: any Error) {
    AppLogging.logger(category: "Longevity").error("Read failed, code \((error as NSError).code).")
  }
}

private extension ReadLongevity.Update {
  var section: ReadLongevity.Section {
    switch self {
    case .fitness: .fitness
    case .sleep: .sleep
    case .restingHeartRate: .restingHeartRate
    case .heartPoints: .heartPoints
    }
  }
}
