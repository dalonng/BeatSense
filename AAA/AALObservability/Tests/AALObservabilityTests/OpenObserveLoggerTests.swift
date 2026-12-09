@testable import AALObservability
import Foundation
import Logging
import OpenObserveLogs
import Synchronization
import Testing

@Test func `logging levels reach the matching OpenObserve severity`() {
  let destination = RecordingOpenObserveLogger()
  var logger = Logging.Logger(label: "Test") { _ in OpenObserveLogger(destination: destination) }
  logger.logLevel = .trace

  let levels: [Logging.Logger.Level] = [.trace, .debug, .info, .notice, .warning, .error, .critical]
  for level in levels {
    logger.log(level: level, "Diagnostic event")
  }

  let expected: [OpenObserveLogs.LogLevel] = [.debug, .debug, .info, .notice, .warn, .error, .critical]
  #expect(destination.entries.map(\.severity) == expected.map(\.rawValue))
}

@Test func `metadata and errors reach OpenObserve with per-event overrides`() throws {
  let destination = RecordingOpenObserveLogger()
  var logger = Logging.Logger(label: "Test") { _ in
    OpenObserveLogger(
      metadataProvider: .init { ["context": "provider", "scope": "provider", "operation": "provider"] },
      destination: destination
    )
  }
  logger[metadataKey: "scope"] = "logger"
  logger[metadataKey: "operation"] = "logger"
  logger.warning("Operation failed", error: TestError.failed, metadata: [
    "operation": "event",
    "details": ["steps": ["load", "save"]],
  ])

  let entry = try #require(destination.entries.first)
  #expect(entry.message == "Operation failed")
  #expect(entry.error as? TestError == .failed)
  let decoder = JSONDecoder()
  #expect(try decoder.decode(String.self, from: #require(entry.attributes["context"])) == "provider")
  #expect(try decoder.decode(String.self, from: #require(entry.attributes["scope"])) == "logger")
  #expect(try decoder.decode(String.self, from: #require(entry.attributes["operation"])) == "event")
  let details = try decoder.decode([String: [String]].self, from: #require(entry.attributes["details"]))
  #expect(details["steps"] == ["load", "save"])
}

private enum TestError: Error, Equatable {
  case failed
}

private final class RecordingOpenObserveLogger: OpenObserveLogs.LoggerProtocol {
  struct Entry: Sendable {
    let severity: Int
    let message: String
    let error: any Error?
    let attributes: [String: Data]
  }

  private let storage = Mutex<[Entry]>([])

  var entries: [Entry] {
    storage.withLock { $0 }
  }

  func log(level: OpenObserveLogs.LogLevel, message: String, error: any Error?, attributes: [String: any Encodable]?) {
    let encoder = JSONEncoder()
    let encoded = attributes?.compactMapValues { try? encoder.encode($0) } ?? [:]
    storage.withLock { $0.append(Entry(severity: level.rawValue, message: message, error: error, attributes: encoded)) }
  }

  func addAttribute(forKey _: String, value _: any Encodable) {}
  func removeAttribute(forKey _: String) {}
  func addTag(withKey _: String, value _: String) {}
  func removeTag(withKey _: String) {}
  func add(tag _: String) {}
  func remove(tag _: String) {}
}
