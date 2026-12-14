import AAGComponents
import AAODesignSystem
import SwiftUI

struct TodaySleepCard: View {
  let model: TodayViewModel

  var body: some View {
    Group {
      if canOpenDetail {
        NavigationLink(value: TodayDestination.sleep) {
          content
            .accessibilityElement(children: .combine)
        }
        .buttonStyle(.plain)
      } else {
        content
      }
    }
    .background(AppColors.groupedSurface, in: .rect(cornerRadius: 16))
  }

  private var canOpenDetail: Bool {
    switch model.sleepState {
    case .session, .empty: true
    case .loading, .needsConnection, .failed: false
    }
  }

  private var content: some View {
    VStack(alignment: .leading, spacing: AppSpacing.medium) {
      HStack(spacing: AppSpacing.small) {
        header
        if canOpenDetail {
          Spacer(minLength: 0)
          Image(systemName: "chevron.forward")
            .font(.caption.weight(.semibold))
            .foregroundStyle(AppColors.secondaryText)
            .accessibilityHidden(true)
        }
      }
      if case let .session(session) = model.sleepState {
        Divider()
        TodaySleepStages(stageDurations: session.summary.stageDurations)
      }
    }
    .fontDesign(.rounded)
    .padding(AppPadding.regular)
    .frame(maxWidth: .infinity, alignment: .leading)
    .contentShape(.rect)
  }

  private var header: some View {
    ViewThatFits(in: .horizontal) {
      HStack(spacing: AppSpacing.medium) {
        title
        reading
      }
      .fixedSize(horizontal: true, vertical: false)
      VStack(alignment: .leading, spacing: AppSpacing.small) {
        title
        reading
      }
    }
  }

  private var title: some View {
    Label {
      Text(.todayHealthSleep)
    } icon: {
      Image(systemName: "bed.double.fill")
        .foregroundStyle(.teal)
    }
    .font(.headline)
    .accessibilityAddTraits(.isHeader)
  }

  @ViewBuilder private var reading: some View {
    switch model.sleepState {
    case let .session(session):
      TodaySleepMetrics(summary: session.summary)
    case .loading:
      ProgressView()
        .accessibilityLabel(Text(.todayHealthLoading))
    case .needsConnection:
      Button(action: model.connectSleep) {
        Text(.todaySleepConnect)
      }
      .buttonStyle(.bordered)
      .disabled(model.isLoading)
    case .empty:
      Text(.todaySleepEmpty)
        .foregroundStyle(AppColors.secondaryText)
    case .failed:
      VStack(alignment: .leading, spacing: AppSpacing.small) {
        Text(.todayHealthMetricFailed)
          .foregroundStyle(AppColors.secondaryText)
        Button(action: model.reload) {
          Text(.todayHealthRetry)
        }
        .buttonStyle(.bordered)
        .disabled(model.isLoading)
      }
    }
  }
}
