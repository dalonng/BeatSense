import AAODesignSystem
import SwiftUI

public struct HealthRetryView: View {
  private let message: Text
  private let spacing: CGFloat
  private let isLoading: Bool
  private let retry: @MainActor () -> Void

  public init(
    message: Text,
    spacing: CGFloat = AppSpacing.small,
    isLoading: Bool = false,
    retry: @escaping @MainActor () -> Void
  ) {
    self.message = message
    self.spacing = spacing
    self.isLoading = isLoading
    self.retry = retry
  }

  public var body: some View {
    VStack(alignment: .leading, spacing: spacing) {
      message
      Button(action: retry) {
        Text(.todayHealthRetry)
      }
      .buttonStyle(.bordered)
      .disabled(isLoading)
    }
  }
}
