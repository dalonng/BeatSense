# AAKHealthKit

通用约定见[仓库根 AGENTS.md](../../AGENTS.md)。本包负责只读 HealthKit 接入，向调用方返回 `AANModels` 值类型。

- `Sources/AppleHealth/` 包含 `AppleHealthClient`、系统错误映射和 `HealthKitDataSource` actor。共享客户端按需创建一个 `HKHealthStore`，供授权、查询和监听共用。
- `Sources/Authorization/` 管理多窗口授权请求。`AppleHealthReadScope.measurements` 对应历史同步的定量指标，`.all` 额外包含睡眠分析，`.heartRate` 和 `.sleep` 用于单项读取。数据可见性由实际查询结果决定。
- `Sources/Queries/` 包含独立的心率和睡眠查询。最近一次心率以 BPM 返回。睡眠查询保留跨界样本的原始起止时间和分期，过滤卧床记录。
- `AppleHealthClient.sleepSummaries(wakingSince:now:calendar:)` 从首个醒来日的前一个本地日零点到指定时刻一次查询睡眠样本，通过 `MainSleepSession` 合并重叠分期。每天选实际睡眠最长的一段，时长相同时取较晚醒来的一段。结果按本地醒来日升序排列，跳过没有可见主睡眠的日期。`sleepSummary(now:calendar:)` 复用相同规则，仅返回当天醒来的主睡眠，或 `nil`。
- 历史查询按指标和固定下界分页，返回新增的父 UUID、删除 UUID 和下一个锚点。展开数量序列时保留每个测量项的时间区间，留存边界由调用方应用。
- 修改查询、单位或授权类型后运行 `AAKHealthKit` 包测试。时间限制、撤回读取权限和合并心率样本按 [README](../../README.md#verify-apple-health-on-a-device) 在真机验收。
