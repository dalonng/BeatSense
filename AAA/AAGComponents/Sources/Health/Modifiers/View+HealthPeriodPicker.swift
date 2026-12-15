import AAODesignSystem
import SwiftUI

public extension View {
  func healthPeriodPickerStyle() -> some View {
    pickerStyle(.segmented)
      .labelsHidden()
      .frame(maxWidth: healthPageMaxWidth)
      .padding(.horizontal, AppPadding.regular)
      .padding(.vertical, AppPadding.small)
      .frame(maxWidth: .infinity)
      .background(AppColors.groupedBackground)
  }
}
