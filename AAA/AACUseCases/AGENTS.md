# AACUseCases

通用约定见[仓库根 AGENTS.md](../../AGENTS.md)。

- `Sources/Today/RefreshTodayHealth.swift` 只在显式连接操作中请求授权，在 MainActor 逐项提交仍适用于当前刷新身份的结果。首次从 Today 连接可一起请求睡眠和定量指标。已有定量授权时只在睡眠卡补充请求睡眠权限，Trends 的授权检查仅覆盖五项定量指标。
- `ReadTodaySleep` 检查睡眠授权请求状态，通过 `SleepSummaryRepository.today()` 读取当天主睡眠的分期片段和摘要。需要连接时抛出 `ReadError.needsAuthorization`，查询成功但没有可见主睡眠时返回 `nil`。
- `LoadSleepHistory` 由 `LaunchManager` 注册并调度。`shouldRun()` 先检查本地睡眠摘要；累计至少 30 个不同醒来日时跳过，少于 30 天才检查睡眠权限请求状态并决定是否回填。成功回填后，在同一进程内按本地日期和时区去重。`RefreshTodayHealth` 独立刷新当天读数。
- `ReadTodayHealth` 从 HealthKit 返回的可见样本生成最近七天的指标和心率摘要。静息心率和 HRV 使用前 28 个完整本地日。Today 与 Trends 在内存中计算个人基线，当日读数独立于历史窗口。
- 修改刷新语义后运行 `AAAFeatures` 的 Today 测试。聚合、百分位与日期范围使用领域值验证。真实权限和样本可见性由签名应用验收。
