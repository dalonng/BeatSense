import AAGComponents
import AAODesignSystem
import SwiftUI

struct TodaySleepDetailScreen: View {
  let model: TodayViewModel

  var body: some View {
    ScrollView {
      Group {
        if model.phase != .ready {
          TodayLoadStatusView(phase: model.phase)
        } else {
          sleepContent
        }
      }
      .healthPageContent()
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
        .healthCardSurface()
    case .empty:
      ContentUnavailableView {
        Label(.todaySleepEmpty, systemImage: "bed.double")
      }
    case .loading:
      ProgressView(.todayHealthLoading)
    case .failed:
      TodaySleepCard(model: model)
    }
  }
}
