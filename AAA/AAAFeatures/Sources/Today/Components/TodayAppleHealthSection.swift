import AAGComponents
import SwiftUI

struct TodayAppleHealthSection: View {
  let model: TodayViewModel

  var body: some View {
    if let status {
      HealthConnectionStatusView(status)
    }
  }

  private var status: HealthConnectionStatus? {
    switch model.phase {
    case .loading: .loading(.todayHealthLoading)
    case .needsConnection: .needsConnection(description: .todayHealthConnectDescription, connect: model.connect)
    case .unavailable: .unavailable
    case .restricted: .restricted
    case .failed: .failed(retry: model.reload)
    case .ready: nil
    }
  }
}
