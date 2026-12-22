import AACUseCases
import AANModels
import OSLog
import SwiftUI

struct HealthStorageOverviewScreen: View {
  private typealias Snapshot = ReadHealthStorageOverview.Snapshot

  private enum Phase {
    case loading
    case loaded(Snapshot)
    case failed
  }

  private let readOverview = ReadHealthStorageOverview()
  @State private var phase = Phase.loading
  @State private var requestID = UUID()
  @State private var isRefreshing = false

  var body: some View {
    ZStack {
      switch phase {
      case .loading:
        ProgressView {
          Text(.dashboardStorageTitle)
        }
      case let .loaded(snapshot):
        overview(snapshot)
          .privacySensitive()
          .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
              if isRefreshing {
                ProgressView()
                  .accessibilityLabel(Text(.dashboardStorageRefresh))
              } else {
                Button {
                  requestID = UUID()
                } label: {
                  Label(.dashboardStorageRefresh, systemImage: "arrow.clockwise")
                }
              }
            }
          }
      case .failed:
        ContentUnavailableView {
          Label(.dashboardStorageFailed, systemImage: "exclamationmark.triangle")
        } actions: {
          Button {
            requestID = UUID()
          } label: {
            Text(.dashboardStorageRetry)
          }
        }
      }
    }
    .navigationTitle(Text(.dashboardStorageTitle))
    .navigationBarTitleDisplayMode(.inline)
    .task(id: requestID) { await read() }
  }

  private func overview(_ snapshot: Snapshot) -> some View {
    List {
      Section {
        if snapshot.measurementCount == 0, snapshot.sleep.records.count == 0, snapshot.stagedPageCount == 0 {
          Text(.dashboardStorageEmpty)
            .foregroundStyle(.secondary)
        }
        timestamp(.dashboardStorageReadAt, snapshot.readAt)
        count(.dashboardStorageMeasurements, snapshot.measurementCount)
        count(.dashboardStoragePendingPages, snapshot.stagedPageCount)
      } footer: {
        Text(.dashboardStorageExplanation)
      }

      Section {
        ForEach(snapshot.measurements, id: \.metric) { item in
          DisclosureGroup {
            recordDates(item.records)
            count(.dashboardStorageDailyValues, item.dailyValueCount)
            if item.metric == .restingHeartRate || item.metric == .heartRateVariability || item.metric == .vo2Max {
              if let days = item.baselineValidDays {
                count(.dashboardStorageBaselineDays, days)
              } else {
                stored(.dashboardStorageBaselineDays, false)
              }
            }
            count(.dashboardStoragePendingPages, item.stagedPageCount)
            anchors(item.records)
            if item.metric == .restingHeartRate {
              restingHeartRateCoverage(snapshot.restingHeartRate)
            }
          } label: {
            count(item.metric.storageTitle, item.records.count)
          }
        }
      }

      Section {
        DisclosureGroup {
          recordDates(snapshot.sleep.records)
          stored(.dashboardStorageSleepStages, snapshot.sleep.hasStages)
          anchors(snapshot.sleep.records)
        } label: {
          count(.dashboardStorageSleep, snapshot.sleep.records.count)
        }
      }
    }
  }

  @ViewBuilder
  private func restingHeartRateCoverage(_ coverage: [ReadHealthStorageOverview.RestingHeartRateCoverage]) -> some View {
    if coverage.isEmpty {
      Text(.dashboardStorageNoVerifiedReadings)
        .foregroundStyle(.secondary)
    } else {
      ForEach(coverage, id: \.window) { days in
        VStack(alignment: .leading, spacing: 6) {
          Text(.dashboardStorageBaselineWindow(days.window.rawValue, days.window.minimumValidDays))
            .font(.subheadline.weight(.semibold))
            .accessibilityAddTraits(.isHeader)
          count(.dashboardStorageReadingDays, days.readingDays)
          count(.dashboardStorageSourceDays, days.sourceDays)
          count(.dashboardStorageModelDays, days.modelDays)
        }
      }
    }
  }

  @ViewBuilder
  private func recordDates(_ records: StoredHealthRecords) -> some View {
    if let earliest = records.earliest, let latest = records.latest {
      timestamp(.dashboardStorageEarliest, earliest)
      timestamp(.dashboardStorageLatest, latest)
    }
  }

  @ViewBuilder
  private func anchors(_ records: StoredHealthRecords) -> some View {
    stored(.dashboardStorageRecentAnchor, records.hasRecentAnchor)
    stored(.dashboardStorageOlderAnchor, records.hasOlderAnchor)
  }

  private func timestamp(_ label: LocalizedStringResource, _ date: Date) -> some View {
    LabeledContent {
      Text(date, format: .dateTime.year().month().day().hour().minute().second())
        .multilineTextAlignment(.trailing)
    } label: {
      Text(label)
    }
  }

  private func count(_ label: LocalizedStringResource, _ value: Int) -> some View {
    LabeledContent {
      Text(value, format: .number)
        .monospacedDigit()
    } label: {
      Text(label)
    }
  }

  private func stored(_ label: LocalizedStringResource, _ present: Bool) -> some View {
    LabeledContent {
      Text(present ? .dashboardStorageStored : .dashboardStorageNotStored)
    } label: {
      Text(label)
    }
  }

  private func read() async {
    // Keep the current list mounted during refresh to preserve expanded rows.
    if case .failed = phase {
      phase = .loading
    }
    isRefreshing = true
    defer { isRefreshing = false }
    do {
      let snapshot = try await readOverview()
      try Task.checkCancellation()
      phase = .loaded(snapshot)
    } catch {
      guard !Task.isCancelled else {
        return
      }
      let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "BeatSense", category: "HealthStorageOverview")
      logger.error("Storage overview read failed, code \((error as NSError).code, privacy: .public)")
      phase = .failed
    }
  }
}

private extension TodayHealthMetric {
  var storageTitle: LocalizedStringResource {
    switch self {
    case .heartRate: .dashboardStorageHeartRate
    case .bloodOxygen: .dashboardStorageBloodOxygen
    case .respiratoryRate: .dashboardStorageRespiratoryRate
    case .restingHeartRate: .dashboardStorageRestingHeartRate
    case .heartRateVariability: .dashboardStorageHeartRateVariability
    case .vo2Max: .dashboardStorageCardioFitness
    }
  }
}
