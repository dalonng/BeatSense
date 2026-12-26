import AACUseCases
import AAGComponents
import AAODesignSystem
import SwiftUI
#if AABDEVELOP
  import AABDevelop
#endif

struct LongevityScreen: View {
  @State private var request: ReadLongevity.Access?
  let model: LongevityViewModel
  let active: Bool
  let recommendedSleepHours: ClosedRange<Int>?

  var body: some View {
    NavigationStack {
      ScrollView {
        LongevityContent(model: model, recommendedSleepHours: recommendedSleepHours, requesting: request) {
          request = $0
        }
        .healthPageContent(alignment: .leading)
      }
      .background(AppColors.groupedBackground)
      .navigationTitle(Text(.tabLongevity))
      .navigationBarTitleDisplayMode(.inline)
    }
    .task(id: request) {
      if let request {
        await model.requestAccess(request)
        self.request = nil
      }
    }
    .readSection(.fitness, from: model, active: active)
    .readSection(.sleep, from: model, active: active)
    .readSection(.restingHeartRate, from: model, active: active)
    .readSection(.heartPoints, from: model, active: active)
  }
}

private extension View {
  /// A sleep correction must not cancel a long-running physical effort query.
  func readSection(_ section: ReadLongevity.Section, from model: LongevityViewModel, active: Bool) -> some View {
    let id = active ? model.pending[section] : nil
    return task(id: id) {
      if let id {
        #if AABDEVELOP
          await HealthKitLaunchHistory.withReason(.longevity) { await model.load(section, id: id) }
        #else
          await model.load(section, id: id)
        #endif
      }
    }
  }
}
