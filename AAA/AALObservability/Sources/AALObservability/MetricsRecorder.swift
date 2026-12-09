@MainActor
public protocol MetricsRecorder {
  /// Records the elapsed time since the current RUM view started.
  func recordTiming(named name: String)
}
