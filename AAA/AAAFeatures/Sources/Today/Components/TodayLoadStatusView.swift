import AAGComponents
import SwiftUI

struct TodayLoadStatusView: View {
  let phase: TodayViewModel.Phase

  var body: some View {
    switch phase {
    case .loading: HealthLoadStatusView(.loading(.todayHealthLoading))
    case .failed: HealthLoadStatusView(.failed)
    case .ready: EmptyView()
    }
  }
}
