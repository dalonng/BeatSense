import AAODesignSystem
import SwiftUI

extension View {
  func todayReadingStatus(
    _ label: LocalizedStringResource,
    indicator: (systemImage: String, color: Color)?
  ) -> some View {
    let status = HStack(alignment: .lastTextBaseline, spacing: AppSpacing.tiny) {
      Text(label)
        .multilineTextAlignment(.trailing)
        .fixedSize(horizontal: false, vertical: true)
      if let indicator {
        Image(systemName: indicator.systemImage)
          .imageScale(.large)
          .accessibilityHidden(true)
      }
    }
    .foregroundStyle(indicator?.color ?? AppColors.primaryText)
    .font(.footnote.weight(.medium))
    return ViewThatFits(in: .horizontal) {
      HStack(spacing: 0) {
        self
        Spacer(minLength: AppSpacing.small)
        status.fixedSize()
      }
      VStack(alignment: .leading, spacing: AppSpacing.tiny) {
        self
        status.frame(maxWidth: .infinity, alignment: .trailing)
      }
    }
  }
}
