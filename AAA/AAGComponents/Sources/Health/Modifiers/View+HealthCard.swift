import AAODesignSystem
import SwiftUI

public extension View {
  func healthCardSurface() -> some View {
    background(AppColors.groupedSurface, in: .rect(cornerRadius: 16))
  }

  func healthCardContent() -> some View {
    frame(maxWidth: .infinity, alignment: .leading)
      .padding(AppPadding.regular)
      .healthCardSurface()
  }
}
