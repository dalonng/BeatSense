import Foundation

enum TrendsPeriod: Int, CaseIterable {
  case sevenDays = 7
  case thirtyDays = 30

  var label: LocalizedStringResource {
    switch self {
    case .sevenDays: .trendsSevenDays
    case .thirtyDays: .trendsThirtyDays
    }
  }
}
