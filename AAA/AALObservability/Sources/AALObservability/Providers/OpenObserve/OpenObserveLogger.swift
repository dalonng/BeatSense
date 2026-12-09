import Logging
import OpenObserveLogs

struct OpenObserveLogger: Logging.LogHandler {
  var logLevel: Logging.Logger.Level = .debug
  var metadata: Logging.Logger.Metadata = [:]
  var metadataProvider: Logging.Logger.MetadataProvider?
  let destination: any OpenObserveLogs.LoggerProtocol

  subscript(metadataKey key: String) -> Logging.Logger.Metadata.Value? {
    get { metadata[key] }
    set { metadata[key] = newValue }
  }

  func log(event: Logging.LogEvent) {
    let level: OpenObserveLogs.LogLevel = switch event.level {
    case .trace, .debug: .debug
    case .info: .info
    case .notice: .notice
    case .warning: .warn
    case .error: .error
    case .critical: .critical
    }

    // Merge per-event attributes locally to keep shared SDK logger state intact.
    var attributes = metadataProvider?.get() ?? [:]
    attributes.merge(metadata) { _, loggerValue in loggerValue }
    attributes.merge(event.metadata ?? [:]) { _, eventValue in eventValue }

    destination.log(
      level: level,
      message: event.message.description,
      error: event.error,
      attributes: attributes.mapValues(MetadataAttribute.init)
    )
  }

  private struct MetadataAttribute: Encodable {
    let value: Logging.Logger.Metadata.Value

    func encode(to encoder: any Encoder) throws {
      var container = encoder.singleValueContainer()
      switch value {
      case let .string(text):
        try container.encode(text)
      case let .stringConvertible(convertible):
        try container.encode(convertible.description)
      case let .array(values):
        try container.encode(values.map(Self.init))
      case let .dictionary(values):
        try container.encode(values.mapValues(Self.init))
      }
    }
  }
}
