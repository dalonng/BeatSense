import AARFoundation
import Foundation
import Logging
import OpenObserveCore
import OpenObserveLogs
import OpenObserveRUM

@MainActor
final class OpenObserveProvider: MetricsRecorder, EventRecorder {
  let logger: Logging.Logger
  let logHandlerFactory: AppLogging.HandlerFactory
  private let core: any OpenObserveCoreProtocol
  private var monitor: any RUMMonitorProtocol?

  var isRUMEnabled: Bool {
    monitor != nil
  }

  init?() {
    guard ObservabilityConfiguration.trackingConsentGranted,
          let clientToken = ObservabilityConfiguration.productionClientToken,
          !clientToken.isEmpty, !OpenObserve.isInitialized()
    else {
      return nil
    }

    let service = "beatsense"
    let core = OpenObserve.initialize(
      with: .init(clientToken: clientToken, env: "production", service: service),
      trackingConsent: .granted
    )
    guard OpenObserve.isInitialized() else {
      return nil
    }

    Logs.enable(with: .init(customEndpoint: OpenObserveConfiguration.logs), in: core)

    self.core = core
    let factory: AppLogging.HandlerFactory = { label, metadataProvider in
      let destination = OpenObserveLogs.Logger.create(with: .init(service: service, name: label))
      return OpenObserveLogger(metadataProvider: metadataProvider, destination: destination)
    }
    logHandlerFactory = factory
    logger = Logging.Logger(label: "OpenObserve", factory: factory)
  }

  func startRUM() {
    guard monitor == nil else {
      return
    }

    RUM.enable(
      with: .init(
        applicationID: ObservabilityConfiguration.productionApplicationID,
        sessionSampleRate: 100,
        uiKitViewsPredicate: DefaultUIKitRUMViewsPredicate(),
        swiftUIViewsPredicate: DefaultSwiftUIRUMViewsPredicate(),
        urlSessionTracking: .init(),
        trackBackgroundEvents: true,
        customEndpoint: OpenObserveConfiguration.rum,
        trackAnonymousUser: false
      ),
      in: core
    )

    monitor = RUMMonitor.shared(in: core)
  }

  func recordTiming(named name: String) {
    monitor?.addTiming(name: name)
  }

  func recordEvent(named name: String) {
    monitor?.addAction(type: .custom, name: name, attributes: [:])
  }
}
