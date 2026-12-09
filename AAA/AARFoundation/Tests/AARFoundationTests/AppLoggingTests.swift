@testable import AARFoundation
import Logging
import Synchronization
import Testing

@Test func `logging adds the configured handler with the app threshold and metadata provider`() {
  let messages = RecordedMessages()
  let configuration = AppLogging.Configuration(
    logLevel: .warning,
    metadataProvider: .init { ["phase": "launch"] },
    additionalHandlerFactory: { label, provider in
      RecordingHandler(label: label, metadataProvider: provider, messages: messages)
    }
  )
  let handler = configuration.makeHandler(label: "Launch", provider: configuration.metadataProvider)
  #expect(handler is MultiplexLogHandler)

  let logger = Logger(label: "Launch") { _ in handler }
  logger.info("Below the threshold")
  logger.warning("Startup diagnostic")

  #expect(messages.values == ["Launch | launch | Startup diagnostic"])
}

@Test func `logging uses the system handler when the additional handler is unavailable`() {
  let configuration = AppLogging.Configuration(logLevel: .info)
  let handler = configuration.makeHandler(label: "Launch", provider: nil)

  #expect(handler is OSLogHandler)
  #expect(handler.logLevel == .info)
}

private final class RecordedMessages: Sendable {
  let storage = Mutex<[String]>([])

  var values: [String] {
    storage.withLock { $0 }
  }
}

private struct RecordingHandler: LogHandler {
  let label: String
  var logLevel: Logger.Level = .trace
  var metadata: Logger.Metadata = [:]
  var metadataProvider: Logger.MetadataProvider?
  let messages: RecordedMessages

  subscript(metadataKey key: String) -> Logger.Metadata.Value? {
    get { metadata[key] }
    set { metadata[key] = newValue }
  }

  func log(event: LogEvent) {
    let phase = metadataProvider?.get()["phase"]?.description ?? ""
    messages.storage.withLock { $0.append("\(label) | \(phase) | \(event.message)") }
  }
}
