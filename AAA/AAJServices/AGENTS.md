# AAJServices

通用约定见[仓库根 AGENTS.md](../../AGENTS.md)。业务仓库位于 `Sources/Repositories/`。

- `SleepSummaryRepository` 在读取系统睡眠样本时通过 `@Dependency(\.appleHealthClient)` 获取客户端。系统授权和样本读取约定见 [AAKHealthKit](../AAKHealthKit/AGENTS.md)。
- `today(now:calendar:)` 只核对当天醒来的主睡眠，返回 `SleepSession?`，仅持久化摘要。`last30Days(now:calendar:)` 核对今天及此前 29 个本地醒来日，按醒来时间升序返回可见的 `[SleepSummary]`。
- 两个入口都从 HealthKit 查询并在返回前整批替换对应日期范围的本地摘要。仓库串行处理跨窗口的读写，读取或保存失败向调用方抛出。启动回填的去重由 `AACUseCases.LoadSleepHistory` 管理。
- `hasThirtyDaysOfSleepHistory()` 查询本地睡眠摘要数量，至少 30 个不同醒来日即返回 `true`，日期可以不连续，也可以早于本次回填窗口。存储查询失败时向调用方抛出错误。
- `HealthMeasurementRepository` 只依赖 `HealthMeasurementStore` 读写测量、每日趋势、基线和锚点，`SleepSummaryRepository` 通过 `SleepSummaryStore` 读写睡眠摘要。两个 Store 在存储包内部共用同一数据库。同一指标的 HealthKit 查询、用例计算和保存按刷新顺序串行处理。首次回填 30 个本地日，随后从各指标已提交的锚点接续。详情查询只允许读取已核对区间，趋势查询从 SwiftData 返回当前日期和时区已核对的日值与基线。
