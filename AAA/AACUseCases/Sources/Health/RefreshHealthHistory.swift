import AAJServices
import AANModels
import AARFoundation
import Dependencies
import Foundation

@MainActor
public final class RefreshHealthHistory {
  public enum Request: Sendable, Equatable {
    case automatic
    case changes(Set<HealthChange>)
  }

  public enum Update: Sendable {
    case failed
    case snapshot(TodayHealthSnapshot)
    case readingMeasurements
    case synchronized(Set<TodayHealthMetric>, context: HealthDateContext)
    case sleep(SleepSession?, durations: [DailyHealthValue])
    case sleepFailed
    case sleepHeartRate(SleepHeartRate)
    case measurement(TodayHealthMetric, TodayHealthReading)
  }

  private nonisolated static let logger = AppLogging.logger(category: "HealthHistory")
  private nonisolated static let performance = AppLogging.logger(category: "TodayPerformance")
  @Dependency(\.todaySnapshotRepository) private var snapshots
  private let synchronizeMeasurement = SynchronizeMeasurementHistory()
  private let synchronizeSleep = SynchronizeSleepHistory()
  private let readTodaySleep = ReadTodaySleep()

  /// Scoped to this foreground coordinator. The launch preview never participates in a partial refresh.
  private var live: HealthRefreshState?

  public init() {}

  /// The window must confirm read access before starting a refresh.
  /// Returns the submitted card snapshot, or nil if the refresh stopped or the preview write failed.
  public func callAsFunction(
    _ request: Request = .automatic,
    context: HealthDateContext,
    loadID: UUID = UUID(),
    isCurrent: @MainActor () -> Bool,
    onUpdate: @MainActor (Update) -> Void
  ) async -> TodayHealthSnapshot? {
    guard !Task.isCancelled, isCurrent() else {
      return nil
    }
    let started = ContinuousClock.now
    defer { TodayLoadTrace.current?.record(.refresh, .refresh, started.duration(to: .now)) }
    guard let history = ReadDailyHealthTrend(now: context.now, calendar: context.calendar) else {
      onUpdate(.failed)
      return nil
    }
    let plan = await refreshPlan(for: request, context: context)
    guard !Task.isCancelled, isCurrent() else {
      return nil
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
      return nil
    }
    if !plan.metrics.isEmpty {
      onUpdate(.synchronized(next.synchronized, context: context))
    }
    live = next
    return await saveSnapshot(next.snapshot, context: context, started: started)
  }

  private func refreshPlan(for request: Request, context: HealthDateContext) async -> HealthRefreshPlan {
    var plan = HealthRefreshPlan(request: request, previous: live, context: context)
    if plan.includesSleep, !plan.metrics.contains(.heartRate) {
      @Dependency(\.healthMeasurementRepository) var measurements
      await plan.reconcileRetainedHeartRate(with: measurements.heartRateRevision)
    } else if !plan.includesSleep, plan.metrics.contains(.heartRate) {
      @Dependency(\.sleepSummaryRepository) var sleep
      await plan.reconcileRetainedSleep(with: sleep.recentSleepRevision)
    }
    return plan
  }

  /// Read cards after the window confirms access. The preview never verifies history or updates live state.
  public func previewToday(context: HealthDateContext, loadID: UUID) async -> TodayHealthSnapshot? {
    do {
      let (snapshot, elapsed) = try await readSnapshot(context: context)
      guard !Task.isCancelled else {
        return nil
      }
      Self.performance.info("""
      TodayLoad id=\(loadID) snapshotStore=userDefaultsBinaryPlist \
      snapshotResult=\(snapshot == nil ? "miss" : "hit") snapshotReadMs=\(elapsed.logMilliseconds)
      """)
      return snapshot
    } catch {
      if !Task.isCancelled {
        Self.logger.error("Today snapshot read failed with code \((error as NSError).code).")
      }
      return nil
    }
  }

  /// Separate repository work from the wait to deliver the preview on the main actor.
  @concurrent private func readSnapshot(context: HealthDateContext) async throws -> (TodayHealthSnapshot?, Duration) {
    let start = ContinuousClock.now
    do {
      let snapshot = try await snapshots.snapshot(now: context.now, calendar: context.calendar)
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
      plan: plan, trend: history, loadID: loadID, isCurrent: isCurrent, onUpdate: onUpdate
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
    _ snapshot: TodayHealthSnapshot, context: HealthDateContext, started: ContinuousClock.Instant
  ) async -> TodayHealthSnapshot? {
    let interval = TodayLoadTrace.current?.start(.snapshot, .snapshotWrite)
    do {
      try await snapshots.replace(snapshot, asOf: context.now, timeZone: context.calendar.timeZone, started: started)
      interval?.finish()
      return snapshot
    } catch {
      interval?.finish(status: "writeFailed")
      if !Task.isCancelled {
        Self.logger.error("Today snapshot write failed with code \((error as NSError).code).")
      }
      return nil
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
    trend: ReadDailyHealthTrend,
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
      let recent = try await synchronizeSleep(now: plan.context.now, calendar: plan.context.calendar)
      guard !Task.isCancelled, isCurrent() else {
        return (nil, .failed)
      }
      let session = try await readTodaySleep(now: plan.context.now, calendar: plan.context.calendar)
      update = .sleep(session, durations: trend.sleepDurations(from: recent.asleepByWakeDay))
      history = .verified(recent)
      outcome = session == nil ? "empty" : "loaded"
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
    if case let .sleep(session, _) = update {
      return (session?.summary, history)
    }
    return (nil, history)
  }
}
