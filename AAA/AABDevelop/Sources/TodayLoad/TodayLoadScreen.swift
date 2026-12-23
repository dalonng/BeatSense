import AACUseCases
import SwiftUI

struct TodayLoadScreen: View {
  let history: TodayLoadHistory
  @State private var selectedID: UUID?

  var body: some View {
    Group {
      if let report = history.reports.first(where: { $0.id == selectedID }) ?? history.reports.first {
        List {
          summary(report)
          if !report.milestones.isEmpty {
            Section {
              timings(report.milestones)
            } header: {
              Text(.dashboardTodayLoadMilestones)
            }
          }
          ForEach(report.sections, id: \.name) { section in
            Section {
              if let status = section.status {
                LabeledContent(.dashboardTodayLoadOutcome, value: status)
              }
              timings(section.timings)
              if let database = section.database {
                databaseDetails(database)
              }
            } header: {
              Text(verbatim: section.name)
                .textCase(nil)
            }
          }
        }
      } else {
        ContentUnavailableView {
          Label(.dashboardTodayLoadEmpty, systemImage: "stopwatch")
        }
      }
    }
    .navigationTitle(Text(.dashboardTodayLoadTitle))
    .navigationBarTitleDisplayMode(.inline)
  }

  private func summary(_ report: TodayLoadReport) -> some View {
    Section {
      // Follow the latest attempt until the developer selects a specific one.
      Picker(selection: Binding(get: { report.id }, set: { selectedID = $0 })) {
        ForEach(history.reports) { attempt in
          Text(attempt.startedAt, format: .dateTime.hour().minute().second().secondFraction(.fractional(3)))
            .tag(attempt.id)
        }
      } label: {
        Text(.dashboardTodayLoadStart)
      }
      .pickerStyle(.menu)
      LabeledContent(.dashboardTodayLoadTrigger, value: report.trigger)
      LabeledContent(.dashboardTodayLoadOutcome, value: report.outcome)
      LabeledContent {
        duration(report.total)
      } label: {
        Text(.dashboardTodayLoadTotal)
      }
      .font(.headline)
    } footer: {
      Text(.dashboardTodayLoadExplanation)
    }
  }

  private func databaseDetails(_ database: TodayLoadTrace.Database) -> some View {
    DisclosureGroup {
      timings(database.timings)
      if database.skippedSort {
        LabeledContent {
          Text(.dashboardTodayLoadSkipped)
        } label: {
          Text(verbatim: "sort")
        }
      }
      LabeledContent(.dashboardTodayLoadPages, value: database.pages.formatted())
      if database.reconciled {
        LabeledContent(.dashboardTodayLoadInput, value: database.deltaCount.formatted())
        LabeledContent(.dashboardTodayLoadFetched, value: database.fetchedCount.formatted())
        LabeledContent(.dashboardTodayLoadMerged, value: database.mergedCount.formatted())
        if let factor = database.amplification {
          LabeledContent(
            .dashboardTodayLoadAmplification,
            value: factor.formatted(.number.precision(.fractionLength(1))) + "×"
          )
        }
      }
      Text(.dashboardTodayLoadDatabaseNote)
        .font(.caption)
        .foregroundStyle(.secondary)
    } label: {
      LabeledContent(
        .dashboardTodayLoadWaitRatio,
        value: database.waitRatio?.formatted(.percent.precision(.fractionLength(1))) ?? "—"
      )
    }
  }

  private func timings(_ items: [TodayLoadTrace.Timing]) -> some View {
    ForEach(items, id: \.name) { item in
      let label = timingLabel(item.name)
      let value = duration(item.elapsed)
      ViewThatFits(in: .horizontal) {
        HStack(alignment: .firstTextBaseline) {
          label
          Spacer()
          value.foregroundStyle(.secondary).fixedSize()
        }
        VStack(alignment: .leading, spacing: 4) {
          label
          value.foregroundStyle(.secondary)
        }
      }
      .font(.subheadline)
      .accessibilityElement(children: .combine)
    }
  }

  private func timingLabel(_ name: String) -> some View {
    VStack(alignment: .leading, spacing: 3) {
      Text(verbatim: name)
      if let subtitle = TodayLoadTrace.Step(rawValue: name)?.subtitle {
        Text(subtitle)
          .font(.caption)
          .foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
  }

  private func duration(_ value: Duration) -> some View {
    Text(value, format: .units(allowed: [.milliseconds], fractionalPart: .show(length: 2)))
      .monospacedDigit()
      .accessibilityLabel(Text(
        value,
        format: .units(allowed: [.milliseconds], width: .wide, fractionalPart: .show(length: 2))
      ))
  }
}

private extension TodayLoadTrace.Step {
  var subtitle: LocalizedStringResource? {
    switch self {
    case .refresh: .dashboardTodayLoadSubtitleRefresh
    case .sleep: .dashboardTodayLoadSubtitleSleep
    case .sleepSync: .dashboardTodayLoadSubtitleSleepSync
    case .sync: .dashboardTodayLoadSubtitleSync
    case .dailyTrend: .dashboardTodayLoadSubtitleDailyTrend
    case .trendReading: .dashboardTodayLoadSubtitleTrendReading
    case .trendBaseline: .dashboardTodayLoadSubtitleTrendBaseline
    case .project: .dashboardTodayLoadSubtitleProject
    case .baseline: .dashboardTodayLoadSubtitleBaseline
    case .snapshotRead, .snapshotWrite, .elapsed, .acquire,
         .cursor, .healthKit, .commit, .read: nil
    }
  }
}
