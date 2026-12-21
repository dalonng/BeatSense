# AAJServices

通用约定见[仓库根 AGENTS.md](../../AGENTS.md)。业务仓库位于 `Sources/Repositories/`。

- `SleepSummaryRepository` 在读取系统睡眠样本时通过 `@Dependency(\.appleHealthClient)` 获取客户端。系统授权和样本读取约定见 [AAKHealthKit](../AAKHealthKit/AGENTS.md)。
- `SleepSummaryRepository.synchronizeHistory` 首次核对含今天在内的 90 个本地醒来日，有游标时冷启动补读最近 30 个醒来日的主睡眠睡着区间，仅在内存中保留，随后依据睡眠游标核对变更日期。更早的可见历史通过独立游标分页回填。`today` 只从 SwiftData 读取当天主睡眠，返回 `SleepSession?`。
- `HealthSyncQueue` 让不同窗口共享同一类型、同一本地日期和相同日历设置下正在执行的同步。HRV 同步与已有投影的复用还要求主睡眠区间版本匹配。日期或日历不同的同类型请求要等前一笔事务结束，再读取游标。读取或保存失败向调用方抛出。
- 睡眠摘要、当天主睡眠分期和近期游标在同一事务内提交。旧库已有当日摘要但缺少分期时，在增量同步中补齐当天会话。较早的睡眠历史回填只保存摘要和对应同步进度。
- `HealthMeasurementRepository` 只依赖 `HealthMeasurementStore` 读写测量、每日趋势、基线和锚点，`SleepSummaryRepository` 通过 `SleepSummaryStore` 读写睡眠摘要、当日分期和游标。两个 Store 在存储包内部共用同一数据库。同一指标的 HealthKit 查询、用例计算和保存按刷新顺序串行处理。首次回填 90 个本地日，优先续读暂存页，完成后从各指标已提交的锚点接续。详情查询只允许读取已核对区间，趋势查询从 SwiftData 返回当前日期和时区已核对的日值与基线。
