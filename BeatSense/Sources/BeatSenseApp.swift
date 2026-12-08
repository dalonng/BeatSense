import AAAFeatures
import AACUseCases
import AAKHealthKit
import AAMStorages
import Foundation
import SwiftUI

@main
struct BeatSenseApp: App {
  @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

  private let services: AppScreen.Services

  init() {
    AppBootstrapper.shared.configureCoreServices()

    let appleHealth = AppleHealthClient.shared
    let synchronizeHealthHistory = SynchronizeHealthHistory(
      appleHealth: appleHealth,
      store: HealthHistoryStore(),
      retentionDays: UserDefaults.standard.object(forKey: SynchronizeHealthHistory.retentionPreferenceKey) as? Int
        ?? SynchronizeHealthHistory.defaultRetentionDays
    )
    services = AppScreen.Services(appleHealth: appleHealth, synchronizeHealthHistory: synchronizeHealthHistory)
  }

  var body: some Scene {
    WindowGroup {
      AppScreen(services: services)
    }
  }
}
