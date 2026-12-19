import AANModels
import SwiftUI

public extension PersonalHealthBaseline.Window {
  var shortBaselineLabel: LocalizedStringResource? {
    self == .fourWeeks ? nil : .todayBaselineShortWindow(rawValue)
  }
}

extension TodayBaselineAssessment.Position {
  var localizedLabel: LocalizedStringResource {
    switch self {
    case .belowRange: .todayBaselineBelowRange
    case .withinRange: .todayBaselineWithinRange
    case .aboveRange: .todayBaselineAboveRange
    }
  }
}
