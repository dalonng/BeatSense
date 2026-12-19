import SwiftUI
import UIKit

struct DevelopDashboardScreen: View {
  let history: TodayLoadHistory

  var body: some View {
    List {
      Section {
        NavigationLink {
          TodayLoadScreen(history: history)
        } label: {
          Label(.dashboardTodayLoadTitle, systemImage: "stopwatch")
        }
        NavigationLink {
          HealthStorageOverviewScreen()
        } label: {
          Label(.dashboardStorageTitle, systemImage: "externaldrive")
        }
      }
      LabeledContent(
        .dashboardAppVersion,
        value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
      )
      LabeledContent(
        .dashboardBuildNumber,
        value: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—"
      )
      LabeledContent(.dashboardSystemVersion, value: UIDevice.current.systemVersion)
    }
    .navigationTitle(Text(.dashboardTitle))
    .navigationBarTitleDisplayMode(.inline)
  }
}
