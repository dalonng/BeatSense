import AAODesignSystem
import SwiftUI

/// The concentric heart is decorative. None of the rings encodes progress or a score.
public struct FitnessAgeCard<Content: View>: View {
  @Environment(\.dynamicTypeSize) private var typeSize
  private let colors: (start: Color, end: Color)
  private let content: Content

  public init(actualAge: Int?, @ViewBuilder content: () -> Content) {
    // Keep the backdrop stable as the estimate changes. The comparison has its own status color.
    colors = switch actualAge {
    case let age? where age < 40:
      (Color(red: 0.12, green: 0.36, blue: 0.85), Color(red: 0.34, green: 0.16, blue: 0.64))
    case let age? where age < 60:
      (Color(red: 0.02, green: 0.44, blue: 0.54), Color(red: 0.05, green: 0.23, blue: 0.52))
    case .some:
      (Color(red: 0.02, green: 0.43, blue: 0.35), Color(red: 0.03, green: 0.25, blue: 0.31))
    case nil:
      (Color(red: 0.32, green: 0.39, blue: 0.49), Color(red: 0.12, green: 0.18, blue: 0.29))
    }
    self.content = content()
  }

  public var body: some View {
    HStack(spacing: AppSpacing.regular) {
      if !typeSize.isAccessibilitySize {
        heart
          .frame(width: 80, height: 80)
          .accessibilityHidden(true)
      }
      content
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
    }
    .padding(AppPadding.xregular)
    .foregroundStyle(.white)
    .background {
      LinearGradient(
        colors: [colors.start, colors.end],
        startPoint: .topLeading, endPoint: .bottomTrailing
      )
      .overlay(alignment: .trailing) {
        Circle()
          .stroke(.white.opacity(0.06), lineWidth: 22)
          .scaleEffect(1.8)
          .offset(x: 70)
      }
      .clipShape(.rect(cornerRadius: 24))
    }
  }

  private var heart: some View {
    ZStack {
      Circle().fill(.white.opacity(0.1))
      Circle().strokeBorder(.white.opacity(0.45), lineWidth: 1)
      Circle().strokeBorder(.white.opacity(0.28), lineWidth: 4).padding(6)
      Image(systemName: "heart.fill")
        .resizable()
        .scaledToFit()
        .foregroundStyle(.white.gradient)
        .padding(17)
        .shadow(color: .black.opacity(0.15), radius: 4, y: 3)
      Image(systemName: "waveform.path.ecg")
        .font(.title3.bold())
        .foregroundStyle(colors.start)
        .offset(y: -2)
    }
  }
}
