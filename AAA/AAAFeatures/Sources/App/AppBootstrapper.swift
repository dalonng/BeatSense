import AARFoundation
import Foundation
import UIKit

@MainActor
public struct AppBootstrapper: SyncLaunchTask {
  public let name = "ConfigureCoreServices"

  public init() {}

  public func run() {
    guard !Self.isRunningForTestsOrPreviews else {
      return
    }

    #if DEBUG
      AppLogging.bootstrap(.init(logLevel: .debug, enableOSLog: true, enableConsole: true))
    #else
      AppLogging.bootstrap(.init(logLevel: .info, enableOSLog: true, enableConsole: false))
    #endif
  }

  static func configureUIKitDependentSDKs(launchOptions _: [UIApplication.LaunchOptionsKey: Any]?) {
    guard !isRunningForTestsOrPreviews else {
      return
    }

    // Register SDKs here when they require UIKit's launch callback or launch options.
  }

  private static var isRunningForTestsOrPreviews: Bool {
    let environment = ProcessInfo.processInfo.environment
    return environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1"
      || environment["XCTestConfigurationFilePath"] != nil
  }
}
