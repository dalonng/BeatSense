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

  /// Weight each metric by its measured wait and execution, including every committed page.
  var databaseWaitRatio: Double? {
    let imports = sections.compactMap(\.database)
    let wait = imports.reduce(Duration.zero) { $0 + $1.wait }
    let total = imports.reduce(wait) { $0 + $1.execution }
    return total > .zero ? wait / total : nil
  }
}
