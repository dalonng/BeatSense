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
  private let read = ReadLongevity()
  private(set) var pending = Dictionary(uniqueKeysWithValues: Section.allCases.map { ($0, UUID()) })
  private(set) var age: ReadLongevity.Age?
  private(set) var source: URL?
  private(set) var sleep: ReadLongevity.Trend?
  private(set) var regularity: ReadLongevity.Trend?
  private(set) var heartPoints: ReadLongevity.Trend?
  private(set) var restingHeartRate: ReadLongevity.Trend?
  private(set) var fitness: ReadLongevity.Trend?
  private(set) var effortObservationID: UUID?
  @ObservationIgnored private var generation = UUID()
  @ObservationIgnored private var effortChangedDuringRead = false

  func reset() {
    generation = UUID()
    age = nil
    sleep = nil
    regularity = nil
    heartPoints = nil
    restingHeartRate = nil
    fitness = nil
    effortObservationID = nil
    effortChangedDuringRead = false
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
    case .effort: heartPoints = nil
    }
    pending[section] = UUID()
  }

  func observeEffort(id: UUID) async {
    await read.observeEffort { [self] in
      guard id == effortObservationID, !Task.isCancelled else {
        return
      }
      // Finish an in-flight query even during a burst. At most one follow-up read is pending.
      if pending[.heartPoints] == nil {
        pending[.heartPoints] = UUID()
      } else {
        effortChangedDuringRead = true
      }
    }
    if effortObservationID == id {
      effortObservationID = nil
    }
  }

  func load(_ section: Section, id: UUID) async {
    guard pending[section] == id, !Task.isCancelled else {
      return
    }
    do {
      if section == .heartPoints {
        try await prepareEffortRead()
      }
      let result = try await read(section)
      apply(result, id: id)
    } catch {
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

  private func prepareEffortRead() async throws {
    if effortObservationID == nil {
      effortObservationID = UUID()
    }
    // Coalesce the observer's initial delivery with the first read as well as later bursts.
    try await Task.sleep(for: .milliseconds(500))
    try Task.checkCancellation()
    effortChangedDuringRead = false
  }

  func apply(_ update: ReadLongevity.Update, id: UUID) {
    guard !Task.isCancelled else {
      return
    }
    switch update {
    case let .fitness(trend, age, source):
      guard pending[.fitness] == id else {
        return
      }
      pending[.fitness] = nil
      fitness = trend
      self.age = age
      self.source = source
    case let .sleep(duration, regularity):
      guard pending[.sleep] == id else {
        return
      }
      pending[.sleep] = nil
      sleep = duration
      self.regularity = regularity
    case let .restingHeartRate(trend):
      guard pending[.restingHeartRate] == id else {
        return
      }
      pending[.restingHeartRate] = nil
      restingHeartRate = trend
    case let .heartPoints(trend):
      guard pending[.heartPoints] == id else {
        return
      }
      if trend == .needsAuthorization {
        effortObservationID = nil
      }
      pending[.heartPoints] = effortChangedDuringRead ? UUID() : nil
      heartPoints = trend
    }
  }

  private func logFailure(_ error: any Error) {
    AppLogging.logger(category: "Longevity").error("Read failed, code \((error as NSError).code).")
  }
}
