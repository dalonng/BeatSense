import AAODesignSystem
import SwiftUI

public struct HealthConnectionStatusView: View {
  private let status: HealthConnectionStatus

  public init(_ status: HealthConnectionStatus) {
    self.status = status
  }

  public var body: some View {
    GroupBox {
      VStack(alignment: .leading, spacing: AppSpacing.medium) {
        switch status {
        case let .loading(label):
          ProgressView(label)
        case let .needsConnection(description, connect):
          Text(description)
          Button(action: connect) {
            Text(.todayHealthConnect)
          }
          .buttonStyle(.borderedProminent)
        case .unavailable:
          Text(.todayHealthUnavailable)
        case .restricted:
          Text(.todayHealthRestricted)
        case let .failed(retry):
          HealthRetryView(message: Text(.todayHealthFailed), spacing: AppSpacing.medium, retry: retry)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }
}
