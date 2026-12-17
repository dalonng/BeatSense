import AACUseCases
import Foundation

/// A completed foreground attempt. Only operational metadata crosses the diagnostics boundary.
struct TodayLoadReport: Identifiable, Sendable {
  let id: UUID
  let startedAt: Date
  let trigger: String
  let outcome: String
  let total: Duration
  let milestones: [TodayLoadTrace.Timing]
  let sections: [TodayLoadTrace.Section]
}
