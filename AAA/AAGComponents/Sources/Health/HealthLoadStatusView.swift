import SwiftUI

public struct HealthLoadStatusView: View {
  public enum Status {
    case loading(LocalizedStringResource)
    case failed
  }

  private let status: Status

  public init(_ status: Status) {
    self.status = status
  }

  public var body: some View {
    GroupBox {
      Group {
        switch status {
        case let .loading(label):
          ProgressView(label)
        case .failed:
          Text(.todayHealthFailed)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }
}
