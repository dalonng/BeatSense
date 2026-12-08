import UIKit

@MainActor
public final class AppDelegate: NSObject, UIApplicationDelegate {
  public func application(
    _: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
  ) -> Bool {
    AppBootstrapper.configureUIKitDependentSDKs(launchOptions: launchOptions)
    return true
  }
}
