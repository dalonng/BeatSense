import AAODesignSystem
import SwiftUI

let healthPageMaxWidth: CGFloat = 560

public extension View {
  func healthPageContent(alignment: Alignment = .center) -> some View {
    frame(maxWidth: healthPageMaxWidth, alignment: alignment)
      .padding(AppPadding.regular)
      .frame(maxWidth: .infinity)
  }
}
