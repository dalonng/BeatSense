import AALObservability
import AARFoundation
import Foundation
import UIKit
#if AABDEVELOP
  import AABDevelop
#endif

@MainActor
public struct AppBootstrapper: SyncLaunchTask {
  public let name = "ConfigureCoreServices"

  public init() {}

  public func run() {
    guard !Self.isRunningForTestsOrPreviews else {
      return
    }

    #if AABDEVELOP
      HealthKitLaunchHistory.shared.start()
    #endif
    let openObserveHandler = Observability.startLogging()
    #if DEBUG
      AppLogging.bootstrap(.init(logLevel: .debug, enableConsole: true, additionalHandlerFactory: openObserveHandler))
    #else
      AppLogging.bootstrap(.init(logLevel: .info, additionalHandlerFactory: openObserveHandler))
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
