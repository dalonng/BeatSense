import AAODesignSystem
import SwiftUI

public struct HealthRetryView: View {
  private let message: Text
  private let isLoading: Bool
  private let retry: @MainActor () -> Void

  public init(
    message: Text,
    isLoading: Bool = false,
    retry: @escaping @MainActor () -> Void
  ) {
    self.message = message
    self.isLoading = isLoading
    self.retry = retry
  }

  public var body: some View {
    VStack(alignment: .leading, spacing: AppSpacing.small) {
      message
      Button(action: retry) {
        Text(.todayHealthRetry)
      }
      .buttonStyle(.bordered)
      .disabled(isLoading)
    }
  }
}
