import AACUseCases
import AAGComponents
import AAODesignSystem
import SwiftUI

struct TodaySleepDetailScreen: View {
  private enum AgeAction {
    case requestAccess, retry
  }

  @State private var ageAction: AgeAction?
  let model: TodayViewModel

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: AppSpacing.regular) {
        if model.phase != .ready {
          TodayLoadStatusView(phase: model.phase)
        } else {
          sleepContent
          if let recommendations = model.healthReferences.sleep, let result = model.sleepRecommendation {
            TodaySleepAbout(
              recommendations: recommendations,
              recommendation: result.recommendation(in: recommendations),
              usesAdultDefault: result.usesAdultDefault,
              position: model.sleepDurationPosition
            ) {
              ageAccess(for: result)
            }
          }
        }
      }
      .healthPageContent()
    }
    .scrollIndicators(.never, axes: .vertical)
    .background(AppColors.groupedBackground)
    .navigationTitle(Text(.todayHealthSleep))
    .navigationBarTitleDisplayMode(.inline)
    .task(id: ageAction) {
      guard let action = ageAction else {
        return
      }
      await model.loadSleepRecommendation(requestAccess: action == .requestAccess)
      ageAction = nil
    }
  }

  @ViewBuilder private func ageAccess(for result: ReadSleepRecommendation.Result) -> some View {
    if ageAction != nil {
      ProgressView(.todayHealthLoading)
    } else if result == .needsAuthorization {
      Button(.todaySleepUseBirthDate) { ageAction = .requestAccess }
    } else if result == .failed {
      Button(.todaySleepRetryAge) { ageAction = .retry }
    }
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
