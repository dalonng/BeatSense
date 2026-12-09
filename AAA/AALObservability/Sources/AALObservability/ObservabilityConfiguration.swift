import AARFoundation
import Foundation

enum ObservabilityConfiguration {
  static let productionBaseURL = #url("https://openobserve-production-f2389cc3.up.railway.app")
  static let productionApplicationID = Bundle.main.bundleIdentifier ?? ""
  static let productionClientToken = (Bundle.main.object(forInfoDictionaryKey: "OpenObserveClientToken") as? String)?
    .trimmingCharacters(in: .whitespacesAndNewlines)
  static let trackingConsentGranted: Bool = true
}

enum OpenObserveConfiguration {
  static let endpoint = ObservabilityConfiguration.productionBaseURL.appending(path: "rum/v1/default")

  static let logs = endpoint.appending(path: "logs")

  static let rum = endpoint.appending(path: "rum")
}
