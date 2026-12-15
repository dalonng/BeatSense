import AANModels
import SwiftUI

extension TodayBaselineAssessment.Position {
  var localizedLabel: LocalizedStringResource {
    switch self {
    case .belowRange: .todayBaselineBelowRange
    case .withinRange: .todayBaselineWithinRange
    case .aboveRange: .todayBaselineAboveRange
    }
  }
}
