# AACUseCases

通用约定见[仓库根 AGENTS.md](../../AGENTS.md)。

- `PrepareHealthRead` 在用户点击引导页「继续」时一起请求六项定量指标、睡眠分析和可选的出生日期。访问检查只针对七项样本。`ReadSleepRecommendation` 仅在用户点击睡眠详情中的授权按钮时单独申请出生日期。年龄不可用时默认采用成人建议。
- `ObserveHealthChanges` 只向窗口传递变更类型。首次加载、重新激活、日期或时区变化及前台变更通知共用 `RefreshHealthHistory`，页面切换和本地读取重试不发起同步。
- `RefreshHealthHistory` 通过 `SynchronizeSleepHistory` 调用 `SleepSummaryRepository.synchronizeHistory`，成功后再用 `ReadTodaySleep` 从 `SleepSummaryRepository.today` 读取当天的本地 `SleepSession`。无可见主睡眠时返回 `nil`，与读取失败分别处理。
- `RefreshHealthHistory` 按指标调用 `SynchronizeMeasurementHistory` 执行前台增量同步。`ReadDailyHealthTrend` 根据合并后的 30 日样本生成日值和基线。VO₂ Max 使用已核对的近 90 个本地日，取最近有效读数，排除其测量日后至少有 5 个来源和设备型号匹配的有效日才比较个人基线。提交后 `ReadTodayHealth` 从仓库读取已核对的 SwiftData 样本，计算当天呼吸频率均值、七天心率摘要和其他指标的最新读数。空增量时也要检查七天窗口内的样本是否过期。静息心率与 HRV 依次尝试前 28、14、7 个完整本地日。HRV 只比较主睡眠期间的可比 SDNN 读数，按醒来日取中位数。睡眠与 HRV 的变更需要一起核对，其他通知只刷新对应指标。保留同一窗口未变化的已核对结果，完成后发送可读取的指标集合，`RefreshHealthTrends` 只读这些指标的 SwiftData 日值与基线。`ReadHealthTimeline` 仅查询本地已核对区间内的测量。
- 修改刷新语义后运行 `AAAFeatures` 的 Today 测试。聚合、百分位与日期范围使用领域值验证。真实权限和样本可见性由签名应用验收。
