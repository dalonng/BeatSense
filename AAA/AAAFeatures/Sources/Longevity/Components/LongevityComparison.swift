import AACUseCases
import AAODesignSystem
import SwiftUI

/// A lower reading can be favorable. Keep the numeric direction independent of its interpretation.
enum LongevityComparison: Equatable {
  enum Assessment {
    case favorable, unfavorable, neutral

    var label: LocalizedStringResource? {
      switch self {
      case .favorable: .longevityFavorable
      case .unfavorable: .longevityUnfavorable
      case .neutral: nil
      }
    }

    var tint: Color {
      switch self {
      case .favorable: AppColors.success
      case .unfavorable: AppColors.warning
      case .neutral: .gray
      }
    }

    func symbolColor(in scheme: ColorScheme) -> Color {
      if self == .neutral {
        return AppColors.secondaryText
      }
      // The filled symbols need contrast against the white card in light appearance.
      return scheme == .light ? tint.mix(with: .black, by: 0.14) : tint
    }
  }

  case higher(Assessment), lower(Assessment), equal

  static func fitnessAge(_ estimate: FitnessAge, actual: Int) -> Self? {
    guard case let .years(years) = estimate else {
      return nil
    }
    if years == actual {
      return .equal
    }
    return years < actual ? .lower(.favorable) : .higher(.unfavorable)
  }

  var assessment: Assessment {
    switch self {
    case let .higher(assessment), let .lower(assessment): assessment
    case .equal: .neutral
    }
  }

  var symbol: String {
    switch self {
    case .higher: "arrow.up.right.circle.fill"
    case .lower: "arrow.down.right.circle.fill"
    case .equal: "equal.circle.fill"
    }
  }

  var trendLabel: LocalizedStringResource {
    switch self {
    case .higher: .longevityHigher
    case .lower: .longevityLower
    case .equal: .longevityUnchanged
    }
  }

  var ageLabel: LocalizedStringResource {
    switch self {
    case .higher: .longevityOlder
    case .lower: .longevityYounger
    case .equal: .longevitySame
    }
  }
}
