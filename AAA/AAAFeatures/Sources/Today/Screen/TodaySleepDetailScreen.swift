import AAGComponents
import AAODesignSystem
import SwiftUI

struct TodaySleepDetailScreen: View {
  @Environment(\.scenePhase) private var scenePhase

  let model: TodayViewModel

  var body: some View {
    ScrollView {
      Group {
        if scenePhase == .background {
          ProgressView(.todayHealthLoading)
        } else if model.phase != .ready {
          TodayAppleHealthSection(model: model)
        } else {
          sleepContent
        }
      }
      .frame(maxWidth: 560)
      .padding(AppPadding.regular)
      .frame(maxWidth: .infinity)
    }
    .scrollIndicators(.never, axes: .vertical)
    .background(AppColors.groupedBackground)
    .navigationTitle(Text(.todayHealthSleep))
    .navigationBarTitleDisplayMode(.inline)
  }

  @ViewBuilder private var sleepContent: some View {
    switch model.sleepState {
    case let .session(session):
      TodaySleepChart(session: session)
        .fontDesign(.rounded)
        .padding(AppPadding.regular)
        .background(AppColors.groupedSurface, in: .rect(cornerRadius: 16))
    case .empty:
      ContentUnavailableView {
        Label(.todaySleepEmpty, systemImage: "bed.double")
      } actions: {
        Button(action: model.reload) {
          Text(.todayHealthRefresh)
        }
        .disabled(model.isLoading)
      }
    case .loading:
      ProgressView(.todayHealthLoading)
    case .needsConnection, .failed:
      TodaySleepCard(model: model)
    }
  }
}
