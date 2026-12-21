import AAGComponents
import AAODesignSystem
import SwiftUI

/// Coordinates are fractions of the illustration, independent of window size and text scaling.
struct HealthOnboardingArtwork: View {
  var body: some View {
    GeometryReader { canvas in
      let size = canvas.size
      let side = size.width * 0.26
      ZStack {
        symbol("chart.xyaxis.line", .orange, in: size, at: (0.22, 0.11), scale: 0.056)
        symbol("applewatch", .blue, in: size, at: (0.50, 0.075), scale: 0.076)
        symbol("chart.bar.fill", .cyan, in: size, at: (0.77, 0.10), scale: 0.057)

        symbol("bed.double.fill", .teal, in: size, at: (0.35, 0.23), scale: 0.107)
        metric(.sleepHeartRate, in: size, at: (0.665, 0.225), scale: 0.096)
        metric(.measurement(.respiratoryRate), in: size, at: (0.135, 0.37), scale: 0.085)
        symbol("figure.arms.open", .purple, in: size, at: (0.865, 0.345), scale: 0.08)

        Image(decorative: "LaunchMark", bundle: .main)
          .resizable()
          .scaledToFit()
          .padding(side * 0.13)
          .frame(width: side, height: side)
          .background(AppColors.groupedSurface, in: .rect(cornerRadius: side * 0.235))
          .shadow(color: .black.opacity(0.15), radius: side * 0.065, y: 2)
          .position(x: size.width * 0.5, y: size.height * 0.48)

        metric(.measurement(.restingHeartRate), in: size, at: (0.255, 0.56), scale: 0.095)
        metric(.measurement(.bloodOxygen), in: size, at: (0.745, 0.56), scale: 0.092)
        metric(.measurement(.heartRate), in: size, at: (0.09, 0.64), scale: 0.058)
        symbol("circle.hexagongrid.fill", .mint, in: size, at: (0.918, 0.65), scale: 0.067)
        metric(.measurement(.heartRateVariability), in: size, at: (0.50, 0.76), scale: 0.115)
        symbol("list.clipboard", .indigo, in: size, at: (0.28, 0.82), scale: 0.076)
        symbol("timer", .teal, in: size, at: (0.72, 0.82), scale: 0.067)
        symbol("plus", .blue, in: size, at: (0.5, 0.945), scale: 0.058)
      }
    }
    .aspectRatio(1.1, contentMode: .fit)
    .accessibilityHidden(true)
  }

  private func metric(
    _ metric: HealthCardMetric,
    in size: CGSize,
    at point: (x: CGFloat, y: CGFloat),
    scale: CGFloat
  ) -> some View {
    symbol(metric.titleSystemImage, metric.tintColor, in: size, at: point, scale: scale)
  }

  private func symbol(
    _ name: String, _ color: Color, in size: CGSize, at point: (x: CGFloat, y: CGFloat), scale: CGFloat
  ) -> some View {
    let side = size.width * scale
    return Image(systemName: name)
      .resizable()
      .scaledToFit()
      .symbolRenderingMode(.hierarchical)
      .foregroundStyle(color)
      .frame(width: side, height: side)
      .position(x: size.width * point.x, y: size.height * point.y)
  }
}
