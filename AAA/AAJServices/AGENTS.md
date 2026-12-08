# AAJServices

通用约定见[仓库根 AGENTS.md](../../AGENTS.md)。业务仓库位于 `Sources/Repositories/`。

- `SleepSummaryRepository` 与 App 入口共用 `AAKHealthKit.AppleHealthClient.shared`。系统授权和样本读取约定见 [AAKHealthKit](../AAKHealthKit/AGENTS.md)。
- `today(now:calendar:)` 只核对当天醒来的主睡眠，返回 `SleepSummary?`。`last30Days(now:calendar:)` 核对今天及此前 29 个本地醒来日，按醒来时间升序返回可见的 `[SleepSummary]`。
- 两个入口都从 HealthKit 查询并在返回前整批替换对应日期范围的本地摘要。仓库串行处理跨窗口的读写，读取或保存失败向调用方抛出。启动回填的去重由 `AACUseCases.LoadSleepHistory` 管理。
