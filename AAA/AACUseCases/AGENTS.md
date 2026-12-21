# AACUseCases

通用约定见[仓库根 AGENTS.md](../../AGENTS.md)。

- `Sources/Health/RefreshHealthHistory.swift` 只在显式连接操作中请求授权，在 MainActor 逐项提交仍适用于当前刷新身份的结果。首次从 Today 连接可一起请求睡眠和定量指标。已有定量授权时只在睡眠卡补充请求睡眠权限，从 Trends 发起连接只请求五项定量指标。
- `ObserveHealthChanges` 只向窗口传递变更类型。首次加载、重新激活、日期或时区变化及前台变更通知共用 `RefreshHealthHistory`，页面切换和本地读取重试不发起同步。
- `RefreshHealthHistory` 先通过 `SynchronizeSleepHistory` 检查睡眠授权请求状态并调用 `SleepSummaryRepository.synchronizeHistory`，成功后再用 `ReadTodaySleep` 从 `SleepSummaryRepository.today` 读取当天的本地 `SleepSession`。无可见主睡眠时返回 `nil`，需要连接和读取失败分别处理。
- `RefreshHealthHistory` 按指标调用 `SynchronizeMeasurementHistory` 执行前台增量同步。`ReadDailyHealthTrend` 根据合并后的 30 日样本生成日值和基线。提交后 `ReadTodayHealth` 从仓库读取已核对的 SwiftData 样本，计算当天呼吸频率均值、七天心率摘要和其他指标的最新读数。空增量时也要检查七天窗口内的样本是否过期。静息心率与 HRV 依次尝试前 28、14、7 个完整本地日。HRV 只比较主睡眠期间的可比 SDNN 读数，按醒来日取中位数。睡眠与 HRV 的变更需要一起核对，其他通知只刷新对应指标。保留同一窗口未变化的已核对结果，完成后发送可读取的指标集合，`RefreshHealthTrends` 只读这些指标的 SwiftData 日值与基线。`ReadHealthTimeline` 仅查询本地已核对区间内的测量。
- 修改刷新语义后运行 `AAAFeatures` 的 Today 测试。聚合、百分位与日期范围使用领域值验证。真实权限和样本可见性由签名应用验收。
