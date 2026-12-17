import AACUseCases
import Foundation
import Observation

/// Retains only this window's most recent attempts, including interrupted reads.
@MainActor
@Observable
public final class TodayLoadHistory {
  private(set) var reports: [TodayLoadReport] = []

  public init() {}

  public func record(
    attempt: (id: UUID, startedAt: Date),
    result: (trigger: String, outcome: String),
    total: Duration,
    milestones: [TodayLoadTrace.Timing],
    trace: TodayLoadTrace
  ) {
    let report = TodayLoadReport(
      id: attempt.id, startedAt: attempt.startedAt, trigger: result.trigger,
      outcome: result.outcome, total: total, milestones: milestones, sections: trace.sections
    )
    // A superseded attempt can finish after the refresh that replaced it.
    var updated = reports.filter { $0.id != attempt.id }
    let index = updated.firstIndex { $0.startedAt <= attempt.startedAt } ?? updated.endIndex
    updated.insert(report, at: index)
    reports = Array(updated.prefix(20))
  }
}
