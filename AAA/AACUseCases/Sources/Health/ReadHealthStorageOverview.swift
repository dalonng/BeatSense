#if AABDEVELOP
  import AAJServices
  import AANModels
  import Dependencies
  import Foundation

  public struct ReadHealthStorageOverview: Sendable {
    public struct Snapshot: Sendable {
      public let measurements: [MeasurementStorageSummary]
      public let sleep: SleepStorageSummary
      public let readAt: Date

      public var measurementCount: Int {
        measurements.reduce(0) { $0 + $1.records.count }
      }

      public var stagedPageCount: Int {
        measurements.reduce(0) { $0 + $1.stagedPageCount }
      }
    }

    @Dependency(\.healthMeasurementRepository) private var measurements
    @Dependency(\.sleepSummaryRepository) private var sleep

    public init() {}

    public func callAsFunction() async throws -> Snapshot {
      try Task.checkCancellation()
      async let metrics = measurements.storageSummaries()
      async let summaries = sleep.storageSummary()
      let (measurementRows, sleepRows) = try await (metrics, summaries)
      try Task.checkCancellation()
      return Snapshot(measurements: measurementRows, sleep: sleepRows, readAt: .now)
    }
  }
#endif
