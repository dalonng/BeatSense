import AAAFeatures
import SwiftUI

@main
struct BeatSenseApp: App {
  @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

  init() {
    AppBootstrapper().run()
  }

  var body: some Scene {
    WindowGroup {
      AppScreen()
    }
  }
}
