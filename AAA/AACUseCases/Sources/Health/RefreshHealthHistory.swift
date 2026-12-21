import AAJServices
import AANModels
import AARFoundation
import Dependencies
import Foundation

@MainActor
public final class RefreshHealthHistory {
  public typealias Connection = HealthReadScope

  public enum Request: Sendable, Equatable {
    case automatic
    case changes(Set<HealthChange>)
    case connect(Connection)

    /// Sleep-only requests belong to SynchronizeSleepHistory. The measurement pass only checks status in that case.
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
    case sleepHeartRate(SleepHeartRate)
    case measurement(TodayHealthMetric, TodayHealthReading)
  }

  private nonisolated static let logger = AppLogging.logger(category: "HealthHistory")
  private nonisolated static let performance = AppLogging.logger(category: "TodayPerformance")
  @Dependency(\.todaySnapshotRepository) private var snapshots
  private let prepareRead = PrepareHealthRead()
  private let synchronizeMeasurement = SynchronizeMeasurementHistory()
  private let synchronizeSleep = SynchronizeSleepHistory()
  private let readTodaySleep = ReadTodaySleep()

  /// Scoped to this foreground coordinator. The launch preview never participates in a partial refresh.
  private var live = HealthRefreshState()

  public init() {}

  public func discardReadings() {
    live = HealthRefreshState()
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
    defer { TodayLoadTrace.current?.record(.refresh, .refresh, started.duration(to: .now)) }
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
    let plan = await refreshPlan(for: request, now: now, calendar: calendar)
    guard !Task.isCancelled, isCurrent() else {
      return
    }
    if !plan.metrics.isEmpty {
      onUpdate(.readingMeasurements)
    }
    await HealthHistoryBackfill.shared.beginForegroundRefresh()
    let next = await refreshReadings(
      plan: plan, history: history, loadID: loadID, isCurrent: isCurrent, onUpdate: onUpdate
    )
    await HealthHistoryBackfill.shared.endForegroundRefresh()
    guard !Task.isCancelled, isCurrent() else {
      return
    }
    if !plan.metrics.isEmpty {
      onUpdate(.synchronized(next.synchronized))
    }
    live = next
    await saveSnapshot(next.snapshot, asOf: now, timeZone: calendar.timeZone, started: started)
  }

  private func refreshPlan(for request: Request, now: Date, calendar: Calendar) async -> HealthRefreshPlan {
    var plan = HealthRefreshPlan(request: request, previous: live, now: now, calendar: calendar)
    if plan.includesSleep, !plan.metrics.contains(.heartRate) {
      @Dependency(\.healthMeasurementRepository) var measurements
      await plan.reconcileRetainedHeartRate(with: measurements.heartRateRevision)
    } else if !plan.includesSleep, plan.metrics.contains(.heartRate) {
      @Dependency(\.sleepSummaryRepository) var sleep
      await plan.reconcileRetainedSleep(with: sleep.recentSleepRevision)
    }
    return plan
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
    do {
      let snapshot = try await snapshots.snapshot()
      let elapsed = start.duration(to: .now)
      TodayLoadTrace.current?.record(.snapshot, .snapshotRead, elapsed, status: snapshot == nil ? "miss" : "hit")
      return (snapshot, elapsed)
    } catch {
      TodayLoadTrace.current?.record(.snapshot, .snapshotRead, start.duration(to: .now), status: "readFailed")
      throw error
    }
  }

  private func refreshReadings(
    plan: HealthRefreshPlan, history: ReadDailyHealthTrend, loadID: UUID,
    isCurrent: @MainActor () -> Bool, onUpdate: @MainActor (Update) -> Void
  ) async -> HealthRefreshState {
    // Only the HRV import depends on sleep. Ordinary heart rate can publish independently.
    async let independent = refreshIndependentMeasurements(
      plan: plan, history: history, loadID: loadID, isCurrent: isCurrent, onUpdate: onUpdate
    )
    let sleep = await refreshSleep(
      plan: plan, loadID: loadID, isCurrent: isCurrent, onUpdate: onUpdate
    )
    var variability: MetricResult?
    if plan.metrics.contains(.heartRateVariability), !Task.isCancelled, isCurrent() {
      let result = await measurementUpdate(
        for: .heartRateVariability, history: history, plan: plan, loadID: loadID, sleep: sleep.history.recent
      )
      if !Task.isCancelled, isCurrent() {
        variability = result
        onUpdate(.measurement(result.metric, result.measurement.reading))
      }
    }
    var next = await independent
    next.sleep = sleep.summary
    next.sleepHistory = sleep.history
    if let variability {
      next.measurements[variability.metric] = variability.measurement
    }
    if plan.includesSleepHeartRate, !Task.isCancelled, isCurrent() {
      next.sleepHeartRate = await sleepHeartRate(for: next, plan: plan, history: history)
      if !Task.isCancelled, isCurrent() {
        onUpdate(.sleepHeartRate(next.sleepHeartRate))
      }
    }
    return next
  }

  private func sleepHeartRate(
    for state: HealthRefreshState, plan: HealthRefreshPlan, history: ReadDailyHealthTrend
  ) async -> SleepHeartRate {
    switch state.sleepHistory {
    case .needsAuthorization: return .needsAuthorization
    case .failed: return .failed
    case let .verified(sleep):
      guard let revision = state.measurements[.heartRate]?.revision else {
        return .failed
      }
      if let cached = plan.reusableSleepHeartRate(heartRevision: revision, sleepRevision: sleep.revision) {
        return cached
      }
      do {
        let read = ReadSleepHeartRate(history: history, asleepByWakeDay: sleep.asleepByWakeDay)
        return try await read(heartRevision: revision)
      } catch {
        if !Task.isCancelled {
          Self.logger.error("Sleep heart rate read failed with code \((error as NSError).code).")
        }
        return .failed
      }
    }
  }

  private func refreshIndependentMeasurements(
    plan: HealthRefreshPlan, history: ReadDailyHealthTrend, loadID: UUID,
    isCurrent: @MainActor () -> Bool, onUpdate: @MainActor (Update) -> Void
  ) async -> HealthRefreshState {
    var next = plan.retained
    guard !plan.metrics.isEmpty else {
      return next
    }
    await withTaskGroup(of: MetricResult.self) { group in
      for metric in plan.metrics where metric != .heartRateVariability {
        group.addTask {
          await self.measurementUpdate(for: metric, history: history, plan: plan, loadID: loadID)
        }
      }
      for await result in group {
        guard !Task.isCancelled, isCurrent() else {
          group.cancelAll()
          return
        }
        next.measurements[result.metric] = result.measurement
        onUpdate(.measurement(result.metric, result.measurement.reading))
      }
    }
    return next
  }

  private func saveSnapshot(
    _ snapshot: TodayHealthSnapshot, asOf: Date, timeZone: TimeZone, started: ContinuousClock.Instant
  ) async {
    let interval = TodayLoadTrace.current?.start(.snapshot, .snapshotWrite)
    do {
      try await snapshots.replace(snapshot, asOf: asOf, timeZone: timeZone, started: started)
      interval?.finish()
    } catch {
      interval?.finish(status: "writeFailed")
      if !Task.isCancelled {
        Self.logger.error("Today snapshot write failed with code \((error as NSError).code).")
      }
    }
  }
}

private extension RefreshHealthHistory {
  typealias MetricResult = (metric: TodayHealthMetric, measurement: HealthRefreshState.Measurement)

  @concurrent func measurementUpdate(
    for metric: TodayHealthMetric,
    history: ReadDailyHealthTrend,
    plan: HealthRefreshPlan,
    loadID: UUID,
    sleep: SleepSummaryRepository.RecentSleep? = nil
  ) async -> MetricResult {
    let start = ContinuousClock.now
    var committed: (at: ContinuousClock.Instant, revision: UUID)?
    do {
      let timing = try await synchronizeMeasurement(metric, trend: history, sleep: sleep)
      // A failure reading Today's raw samples must not hide a successfully committed trend.
      let synced = ContinuousClock.now
      committed = (synced, timing.revision)
      try Task.checkCancellation()
      let sync = start.duration(to: synced)
      let cached = plan.reusableReading(for: metric, revision: timing.revision)
      let measurement: HealthRefreshState.Measurement
      let read: Duration
      let project: Duration
      if let cached {
        measurement = cached
        read = .zero
        project = .zero
      } else {
        let output = try await history.readToday(metric, asleepByWakeDay: sleep?.asleepByWakeDay ?? [:])
        measurement = .init(
          reading: output.result.reading, revision: timing.revision,
          firstExpiringSample: output.result.firstExpiringSample
        )
        read = output.read
        project = output.project
      }
      TodayLoadTrace.current?.record(
        .measurement(metric), .elapsed, start.duration(to: .now), status: cached == nil ? nil : "reused"
      )
      Self.performance.info("""
      TodayLoad id=\(loadID) metric=\(metric.rawValue) \
      syncMs=\(sync.logMilliseconds) \
      acquireMs=\(timing.acquire.logMilliseconds) \
      cursorMs=\(timing.cursor.logMilliseconds) \
      hkMs=\(timing.healthKit.logMilliseconds) \
      commitMs=\(timing.commit.logMilliseconds) \
      pages=\(timing.pages) \
      changed=\(timing.didChange) \
      readMs=\(read.logMilliseconds) \
      projectMs=\(project.logMilliseconds)
      """)
      return (metric, measurement)
    } catch {
      return failedMeasurement(metric, loadID: loadID, start: start, committed: committed, error: error)
    }
  }

  nonisolated func failedMeasurement(
    _ metric: TodayHealthMetric, loadID: UUID, start: ContinuousClock.Instant,
    committed: (at: ContinuousClock.Instant, revision: UUID)?, error: any Error
  ) -> MetricResult {
    let end = ContinuousClock.now
    let elapsed = start.duration(to: end)
    let saved = committed != nil
    let stage = saved ? "read" : "sync"
    if let trace = TodayLoadTrace.current {
      if let committed {
        trace.record(.measurement(metric), .read, committed.at.duration(to: end))
      }
      let status = Task.isCancelled ? "cancelled" : "\(stage)Failed"
      trace.record(.measurement(metric), .elapsed, elapsed, status: status)
    }
    Self.performance.info("""
    TodayLoad id=\(loadID) metric=\(metric.rawValue) \
    interruptedAt=\(stage) elapsedMs=\(elapsed.logMilliseconds)
    """)
    if !Task.isCancelled {
      let code = (error as NSError).code
      Self.logger.error("Metric read failed for \(metric.rawValue), code \(code).")
    }
    return (metric, .init(reading: .failed, revision: committed?.revision))
  }
}

private extension RefreshHealthHistory {
  func refreshSleep(
    plan: HealthRefreshPlan,
    loadID: UUID,
    isCurrent: @MainActor () -> Bool,
    onUpdate: @MainActor (Update) -> Void
  ) async -> (summary: SleepSummary?, history: HealthRefreshState.SleepHistory) {
    guard plan.includesSleep else {
      let retained = plan.retained
      return (retained.sleep, retained.sleepHistory)
    }
    let history: HealthRefreshState.SleepHistory
    let start = ContinuousClock.now
    let update: Update
    let outcome: String
    do {
      let recent = try await synchronizeSleep(
        now: plan.now, calendar: plan.calendar, requestAuthorization: plan.requestsSleepAuthorization
      )
      guard !Task.isCancelled, isCurrent() else {
        return (nil, .failed)
      }
      let session = try await readTodaySleep(now: plan.now, calendar: plan.calendar)
      update = .sleep(session)
      history = .verified(recent)
      outcome = session == nil ? "empty" : "loaded"
    } catch SynchronizeSleepHistory.Failure.needsAuthorization {
      update = .sleepNeedsAuthorization
      history = .needsAuthorization
      outcome = "needsAuthorization"
    } catch is CancellationError where plan.requestsSleepAuthorization {
      update = .sleepNeedsAuthorization
      history = .needsAuthorization
      outcome = "needsAuthorization"
    } catch {
      update = .sleepFailed
      history = .failed
      outcome = Task.isCancelled ? "cancelled" : "failed"
    }
    let elapsed = start.duration(to: .now)
    TodayLoadTrace.current?.record(.sleep, .elapsed, elapsed, status: outcome)
    Self.performance.info(
      "TodayLoad id=\(loadID) metric=sleep elapsedMs=\(elapsed.logMilliseconds) outcome=\(outcome)"
    )
    guard !Task.isCancelled, isCurrent() else {
      return (nil, .failed)
    }
    onUpdate(update)
    if case let .sleep(session) = update {
      return (session?.summary, history)
    }
    return (nil, history)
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
}
