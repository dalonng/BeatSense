import AAGComponents
import SwiftUI

enum TrendsPeriod: Int, CaseIterable {
  case sevenDays = 7
  case thirtyDays = 30
  case ninetyDays = 90

  var label: LocalizedStringResource {
    switch self {
    case .sevenDays: .trendsSevenDays
    case .thirtyDays: .trendsThirtyDays
    case .ninetyDays: .trendsNinetyDays
    }
  }

  func interval(endingAt end: Date, calendar: Calendar) -> DateInterval? {
    guard let firstDay = calendar.date(byAdding: .day, value: -rawValue, to: end) else {
      return nil
    }
    return DateInterval(start: calendar.startOfDay(for: firstDay), end: end)
  }
}

struct TrendsPeriodPicker: View {
  @Binding var period: TrendsPeriod
  var periods: [TrendsPeriod] = [.sevenDays, .thirtyDays]

  var body: some View {
    Picker(selection: $period) {
      ForEach(periods, id: \.self) { period in
        Text(period.label)
          .tag(period)
      }
    } label: {
      Text(.trendsDateRange)
    }
    .healthPeriodPickerStyle()
  }
}
