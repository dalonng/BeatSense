import AAAFeatures
import AACUseCases
import AARFoundation
import SwiftUI

@main
struct BeatSenseApp: App {
  @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

  private let launchManager: LaunchManager

  init() {
    launchManager = LaunchManager(syncTasks: [AppBootstrapper()])
    launchManager.register(LoadSleepHistory())
  }

  var body: some Scene {
    WindowGroup {
      AppScreen(launchManager: launchManager)
    }
  }
}
