@MainActor
public protocol EventRecorder {
  func recordEvent(named name: String)
}
