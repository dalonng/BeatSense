import AARFoundation
import Logging

@MainActor
public enum Observability {
  private static var provider: OpenObserveProvider?

  public static var logger: Logger? {
    provider?.logger
  }

  public static var metrics: any MetricsRecorder? {
    rumProvider
  }

  public static var events: any EventRecorder? {
    rumProvider
  }

  private static var rumProvider: OpenObserveProvider? {
    guard let provider, provider.isRUMEnabled else {
      return nil
    }
    return provider
  }

  public static func startLogging() -> AppLogging.HandlerFactory? {
    if provider == nil {
      provider = OpenObserveProvider()
    }
    return provider?.logHandlerFactory
  }

  public static func start() {
    _ = startLogging()
    provider?.startRUM()
  }
}
