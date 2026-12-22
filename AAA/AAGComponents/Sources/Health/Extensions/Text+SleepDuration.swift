import SwiftUI

public extension Text {
  /// Both tabs round down so a night just under seven hours agrees with Today's short-sleep indicator.
  static func sleepDuration(_ seconds: TimeInterval, width: Duration.UnitsFormatStyle.UnitWidth) -> Text {
    guard seconds >= 60 else {
      return Text(.todaySleepStageUnderMinute)
    }
    return Text(
      Duration.seconds(seconds),
      format: .units(allowed: [.hours, .minutes], width: width, fractionalPart: .hide(rounded: .down))
    )
  }
}
