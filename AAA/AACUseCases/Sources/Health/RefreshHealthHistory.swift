import AAJServices
import AANModels
import AARFoundation
import Dependencies
import Foundation

@MainActor
public final class RefreshHealthHistory {
  public enum Request: Sendable, Equatable {
    case automatic
    case refresh
    case changes(Set<HealthChange>)
    case connect(HealthReadScope)

    /// Sleep-only requests belong to ReadTodaySleep. The measurement pass only checks status in that case.
    var measurementAuthorization: HealthReadScope? {
      guard case let .connect(scope) = self, scope != .sleep else {
        return nil
      }
      return scope
    }
  }

  public enum Update: Sendable {
    case needsAuthorization
    case unavailable
    case restricted
    case failed
    case snapshot(TodayHealthSnapshot)
    case readingMeasurements
    case synchronized(Set<TodayHealthMetric>)
    case sleepNeedsAuthorization
    case sleep(SleepSession?)
    case sleepFailed
    case measurement(TodayHealthMetric, TodayHealthReading)
  }

  private nonisolated static let logger = AppLogging.logger(category: "HealthHistory")
  private nonisolated static let performance = AppLogging.logger(category: "TodayPerformance")
  @Dependency(\.healthMeasurementRepository) private var repository
  @Dependency(\.todaySnapshotRepository) private var snapshots
  private let prepareRead = PrepareHealthRead()
  private let readTodaySleep = ReadTodaySleep()

  /// Scoped to this foreground coordinator. The launch preview never participates in a partial refresh.
  private var live = HealthRefreshState()

  public init() {}

  public func discardReadings() {
    live = HealthRefreshState()
  }

  /// Use only the measurements saved by a successful foreground sync.
  @concurrent public func readTimeline(
    for metric: TodayHealthMetric,
    in interval: DateInterval
  ) async throws -> IntradayHealthReadings {
    let end = min(interval.end, .now)
    guard interval.start < end else {
      return IntradayHealthReadings(points: [], respiratoryRateAverage: nil)
    }
    let samples = try await repository.measurements(for: metric, in: DateInterval(start: interval.start, end: end))
    try Task.checkCancellation()
    var timeline = IntradayHealthTimeline(interval: interval)
    for sample in samples {
      timeline.add(sample)
    }
    return timeline.readings
  }

  /// Deliver incremental updates and check the caller's refresh identity on the same actor.
  public func callAsFunction(
    _ request: Request = .automatic,
    loadID: UUID = UUID(),
    restoreSnapshot: Bool = false,
    isCurrent: @MainActor () -> Bool,
    onUpdate: @MainActor (Update) -> Void
  ) async {
    guard !Task.isCancelled, isCurrent() else {
      return
    }
    let started = ContinuousClock.now
    async let preparation = prepareRead(requesting: request.measurementAuthorization)
    if restoreSnapshot, request == .automatic {
      await previewToday(loadID: loadID, isCurrent: isCurrent, onUpdate: onUpdate)
    }
    let status = await preparation
    guard !Task.isCancelled, isCurrent() else {
      return
    }
    if let update = authorizationUpdate(for: status) {
      discardReadings()
      onUpdate(update)
      await saveSnapshot(.init(readings: [:], sleep: nil), asOf: .now, timeZone: .current, started: started)
      return
    }
    guard status == .ready else {
      return
    }

    let now = Date.now
    let calendar = Calendar.current
    guard let history = ReadDailyHealthTrend(now: now, calendar: calendar) else {
      onUpdate(.failed)
      return
    }
    let plan = HealthRefreshPlan(request: request, previous: live, now: now, calendar: calendar)
    if !plan.metrics.isEmpty {
      onUpdate(.readingMeasurements)
    }
    await HealthHistoryBackfill.shared.beginForegroundRefresh()
    async let sleep = refreshSleep(for: request, plan: plan, loadID: loadID, isCurrent: isCurrent, onUpdate: onUpdate)
    var next = await refreshMeasurements(
      plan: plan, history: history, loadID: loadID, isCurrent: isCurrent, onUpdate: onUpdate
    )
    next.sleep = await sleep
    await HealthHistoryBackfill.shared.endForegroundRefresh()
    guard !Task.isCancelled, isCurrent() else {
      return
    }
    live = next
    await saveSnapshot(next.snapshot, asOf: now, timeZone: calendar.timeZone, started: started)
  }

  private func previewToday(
    loadID: UUID,
    isCurrent: @MainActor () -> Bool,
    onUpdate: @MainActor (Update) -> Void
  ) async {
    do {
      let (snapshot, elapsed) = try await readSnapshot()
      guard !Task.isCancelled, isCurrent() else {
        return
      }
      if let snapshot {
        onUpdate(.snapshot(snapshot))
      }
      Self.performance.info("""
      TodayLoad id=\(loadID) snapshotStore=userDefaultsBinaryPlist \
      snapshotResult=\(snapshot == nil ? "miss" : "hit") snapshotReadMs=\(elapsed.logMilliseconds)
      """)
    } catch {
      if !Task.isCancelled {
        Self.logger.error("Today snapshot read failed with code \((error as NSError).code).")
      }
    }
  }

  /// Separate repository work from the wait to deliver the preview on the main actor.
  @concurrent private func readSnapshot() async throws -> (TodayHealthSnapshot?, Duration) {
    let start = ContinuousClock.now
    let snapshot = try await snapshots.snapshot()
    return (snapshot, start.duration(to: .now))
  }

  private func refreshMeasurements(
    plan: HealthRefreshPlan, history: ReadDailyHealthTrend, loadID: UUID,
    isCurrent: @MainActor () -> Bool, onUpdate: @MainActor (Update) -> Void
  ) async -> HealthRefreshState {
    var next = plan.retained
    guard !plan.metrics.isEmpty else {
      return next
    }
    await withTaskGroup(of: MetricResult.self) { group in
      for metric in plan.metrics {
        let cached = plan.reusableReadings[metric]
        group.addTask {
          await self.measurementUpdate(for: metric, history: history, reusable: cached, loadID: loadID)
        }
      }
      for await result in group {
        guard !Task.isCancelled, isCurrent() else {
          group.cancelAll()
          return
        }
        if result.saved {
          next.synchronized.insert(result.metric)
        }
        next.readings[result.metric] = result.reading
        onUpdate(.measurement(result.metric, result.reading))
      }
      if !Task.isCancelled, isCurrent() {
        onUpdate(.synchronized(next.synchronized))
      }
    }
    return next
  }

  private func saveSnapshot(
    _ snapshot: TodayHealthSnapshot, asOf: Date, timeZone: TimeZone, started: ContinuousClock.Instant
  ) async {
    do {
      try await snapshots.replace(snapshot, asOf: asOf, timeZone: timeZone, started: started)
    } catch {
      if !Task.isCancelled {
        Self.logger.error("Today snapshot write failed with code \((error as NSError).code).")
      }
    }
  }

  private struct MetricResult: Sendable {
    let metric: TodayHealthMetric
    let reading: TodayHealthReading
    let saved: Bool
  }

  @concurrent private func measurementUpdate(
    for metric: TodayHealthMetric,
    history: ReadDailyHealthTrend,
    reusable: TodayHealthReading?,
    loadID: UUID
  ) async -> MetricResult {
    let start = ContinuousClock.now
    var saved = false
    do {
      let timing = try await repository.synchronize(
        metric,
        in: history.queryInterval,
        calendar: history.calendar
      ) { samples in
        history(metric, from: samples)
      }
      // A failure reading Today's raw samples must not hide a successfully committed trend.
      saved = true
      let synced = ContinuousClock.now
      let output = try await readTodayReading(
        for: metric, history: history, timing: timing, reusable: reusable
      )
      Self.performance.info("""
      TodayLoad id=\(loadID) metric=\(metric.rawValue) \
      syncMs=\(start.duration(to: synced).logMilliseconds) \
      acquireMs=\(timing.acquire.logMilliseconds) \
      cursorMs=\(timing.cursor.logMilliseconds) \
      hkMs=\(timing.healthKit.logMilliseconds) \
      commitMs=\(timing.commit.logMilliseconds) \
      pages=\(timing.pages) \
      changed=\(timing.didChange) \
      readMs=\(output.read.logMilliseconds) \
      projectMs=\(output.project.logMilliseconds)
      """)
      return MetricResult(metric: metric, reading: output.reading, saved: true)
    } catch {
      let elapsed = start.duration(to: .now)
      let stage = saved ? "read" : "sync"
      Self.performance.info("""
      TodayLoad id=\(loadID) metric=\(metric.rawValue) \
      interruptedAt=\(stage) elapsedMs=\(elapsed.logMilliseconds)
      """)
      if !Task.isCancelled {
        let code = (error as NSError).code
        Self.logger.error("Metric read failed for \(metric.rawValue), code \(code).")
      }
      return MetricResult(metric: metric, reading: .failed, saved: saved)
    }
  }
}

private extension RefreshHealthHistory {
  func refreshSleep(
    for request: Request,
    plan: HealthRefreshPlan,
    loadID: UUID,
    isCurrent: @MainActor () -> Bool,
    onUpdate: @MainActor (Update) -> Void
  ) async -> SleepSummary? {
    guard plan.includesSleep else {
      return plan.retained.sleep
    }
    let start = ContinuousClock.now
    let update: Update
    let outcome: String
    do {
      let session = try await readTodaySleep(requestAuthorization: request == .connect(.sleep))
      update = .sleep(session)
      outcome = session == nil ? "empty" : "loaded"
    } catch ReadTodaySleep.ReadError.needsAuthorization {
      update = .sleepNeedsAuthorization
      outcome = "needsAuthorization"
    } catch is CancellationError where request == .connect(.sleep) {
      update = .sleepNeedsAuthorization
      outcome = "needsAuthorization"
    } catch {
      update = .sleepFailed
      outcome = Task.isCancelled ? "cancelled" : "failed"
    }
    Self.performance.info(
      "TodayLoad id=\(loadID) metric=sleep elapsedMs=\(start.duration(to: .now).logMilliseconds) outcome=\(outcome)"
    )
    guard !Task.isCancelled, isCurrent() else {
      return nil
    }
    onUpdate(update)
    if case let .sleep(session) = update {
      return session?.summary
    }
    return nil
  }

  func authorizationUpdate(for status: PrepareHealthRead.Status) -> Update? {
    switch status {
    case .ready, .cancelled: nil
    case .needsAuthorization: .needsAuthorization
    case .unavailable: .unavailable
    case .restricted: .restricted
    case .failed: .failed
    }
  }

  struct MetricReadOutput: Sendable {
    let reading: TodayHealthReading
    let read: Duration
    let project: Duration
  }

  @concurrent func readTodayReading(
    for metric: TodayHealthMetric,
    history: ReadDailyHealthTrend,
    timing: HealthMeasurementRepository.SyncTiming,
    reusable: TodayHealthReading?
  ) async throws -> MetricReadOutput {
    if !timing.didChange, let reusable {
      return MetricReadOutput(reading: reusable, read: .zero, project: .zero)
    }
    let readStart = ContinuousClock.now
    let samples = try await repository.measurements(for: metric, in: history.readToday.queryInterval(for: metric))
    try Task.checkCancellation()
    let loaded = ContinuousClock.now
    let reading = history.readToday(metric, from: samples).reading
    return MetricReadOutput(reading: reading, read: readStart.duration(to: loaded), project: loaded.duration(to: .now))
  }
}

private extension Duration {
  var logMilliseconds: String {
    String(format: "%.2f", self / .milliseconds(1))
  }
}
