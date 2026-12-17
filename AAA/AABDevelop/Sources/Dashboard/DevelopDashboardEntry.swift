import SwiftUI

public struct DevelopDashboardEntry: ViewModifier {
  private enum Destination: Hashable {
    case dashboard
  }

  @Environment(TodayLoadHistory.self) private var history

  public init() {}

  public func body(content: Content) -> some View {
    content
      .toolbar {
        ToolbarItem(placement: .topBarTrailing) {
          NavigationLink(value: Destination.dashboard) {
            Label(.dashboardTitle, systemImage: "hammer")
          }
        }
      }
      .navigationDestination(for: Destination.self) { _ in
        DevelopDashboardScreen(history: history)
      }
  }
}
