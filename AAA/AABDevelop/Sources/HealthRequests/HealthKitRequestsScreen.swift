import AAKHealthKit
import SwiftUI

struct HealthKitRequestsScreen: View {
  let history: HealthKitLaunchHistory
  @State private var selectedID: UUID?
  @State private var includesSubsequent = false

  var body: some View {
    Group {
      if let report = history.reports.first(where: { $0.id == selectedID }) ?? history.reports.first {
        let counts = includesSubsequent ? report.all : report.startup
        List {
          summary(report, total: counts.values.reduce(0, +))
          Section {
            if counts.isEmpty {
              Text(.dashboardRequestsEmpty)
                .foregroundStyle(.secondary)
            } else {
              ForEach(HealthKitRequestGroup.groups(in: counts), id: \.reason) { group in
                breakdown(group)
              }
            }
          } header: {
            Text(.dashboardRequestsByReason)
          }
        }
      } else {
        ContentUnavailableView {
          Label(.dashboardRequestsEmpty, systemImage: "list.number")
        } description: {
          Text(.dashboardRequestsExplanation)
        }
      }
    }
    .navigationTitle(Text(.dashboardRequestsTitle))
    .navigationBarTitleDisplayMode(.inline)
  }

  private func summary(_ report: HealthKitLaunchReport, total: Int) -> some View {
    Section {
      Picker(selection: Binding(get: { report.id }, set: { selectedID = $0 })) {
        ForEach(history.reports) { launch in
          Text(launch.startedAt, format: .dateTime.year().month().day().hour().minute().second())
            .tag(launch.id)
        }
      } label: {
        Text(.dashboardRequestsLaunch)
      }
      .pickerStyle(.menu)
      Picker(selection: $includesSubsequent) {
        Text(.dashboardRequestsStartup).tag(false)
        Text(.dashboardRequestsSession).tag(true)
      } label: {
        Text(.dashboardRequestsScope)
      }
      .pickerStyle(.menu)
      LabeledContent(.dashboardRequestsTotal, value: total.formatted())
        .font(.headline)
        .monospacedDigit()
    } footer: {
      Text(.dashboardRequestsExplanation)
    }
  }

  private func breakdown(_ group: HealthKitRequestGroup) -> some View {
    DisclosureGroup {
      ForEach(group.requests, id: \.key) { item in
        LabeledContent {
          Text(item.value, format: .number)
            .monospacedDigit()
        } label: {
          VStack(alignment: .leading, spacing: 3) {
            Text(item.key.operation.title)
            if item.key.operation != .dateOfBirth, item.key.operation != .biologicalSex {
              Text(item.key.target.title)
                .font(.caption)
                .foregroundStyle(.secondary)
            }
          }
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
      }
    } label: {
      LabeledContent(group.reason.title, value: group.total.formatted())
        .monospacedDigit()
    }
  }
}

struct HealthKitRequestGroup {
  let reason: HealthKitRequest.Reason
  let total: Int
  let requests: [Dictionary<HealthKitRequest, Int>.Element]

  static func groups(in counts: [HealthKitRequest: Int]) -> [Self] {
    Dictionary(grouping: counts, by: \.key.reason).map { reason, items in
      let requests = items.sorted { left, right in
        if left.value != right.value {
          return left.value > right.value
        }
        if left.key.operation != right.key.operation {
          return left.key.operation.rawValue < right.key.operation.rawValue
        }
        return left.key.target.rawValue < right.key.target.rawValue
      }
      return Self(reason: reason, total: items.reduce(0) { $0 + $1.value }, requests: requests)
    }
    .sorted { $0.total == $1.total ? $0.reason.rawValue < $1.reason.rawValue : $0.total > $1.total }
  }
}

private extension HealthKitRequest.Reason {
  var title: LocalizedStringResource {
    switch self {
    case .accessCheck: .dashboardRequestsReasonAccessCheck
    case .authorization: .dashboardRequestsReasonAuthorization
    case .initialSync: .dashboardRequestsReasonInitialSync
    case .revalidation: .dashboardRequestsReasonRevalidation
    case .healthChange: .dashboardRequestsReasonHealthChange
    case .observation: .dashboardRequestsReasonObservation
    case .sleepRecommendation: .dashboardRequestsReasonSleepRecommendation
    case .backfill: .dashboardRequestsReasonBackfill
    case .longevity: .dashboardRequestsReasonLongevity
    case .other: .dashboardRequestsReasonOther
    }
  }
}

private extension HealthKitRequest.Operation {
  var title: LocalizedStringResource {
    switch self {
    case .authorizationStatus: .dashboardRequestsOperationAuthorizationStatus
    case .authorizationRequest: .dashboardRequestsOperationAuthorizationRequest
    case .authorizedBoundary: .dashboardRequestsOperationAuthorizedBoundary
    case .permittedBoundary: .dashboardRequestsOperationPermittedBoundary
    case .visibilityProbe: .dashboardRequestsOperationVisibilityProbe
    case .observer: .dashboardRequestsOperationObserver
    case .anchoredPage: .dashboardRequestsOperationAnchoredPage
    case .samples: .dashboardRequestsOperationSamples
    case .quantitySeries: .dashboardRequestsOperationQuantitySeries
    case .dateOfBirth: .dashboardRequestsOperationDateOfBirth
    case .biologicalSex: .dashboardRequestsOperationBiologicalSex
    case .latestHeartRate: .dashboardRequestsOperationLatestHeartRate
    }
  }
}

private extension HealthKitRequest.Target {
  var title: LocalizedStringResource {
    switch self {
    case .heartRate: .dashboardStorageHeartRate
    case .restingHeartRate: .dashboardStorageRestingHeartRate
    case .heartRateVariability: .dashboardStorageHeartRateVariability
    case .bloodOxygen: .dashboardStorageBloodOxygen
    case .respiratoryRate: .dashboardStorageRespiratoryRate
    case .vo2Max: .dashboardStorageCardioFitness
    case .sleep: .dashboardRequestsTargetSleep
    case .physicalEffort: .dashboardRequestsTargetPhysicalEffort
    case .dateOfBirth: .dashboardRequestsTargetDateOfBirth
    case .biologicalSex: .dashboardRequestsTargetBiologicalSex
    case .measurements: .dashboardRequestsTargetMeasurements
    case .history: .dashboardRequestsTargetHistory
    case .longevityProfile: .dashboardRequestsTargetLongevityProfile
    case .all: .dashboardRequestsTargetAll
    }
  }
}
