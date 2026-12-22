# AAMStorages

通用约定见[仓库根 AGENTS.md](../../AGENTS.md)。

## 职责与目录

- [Sleep](Sources/Sleep/) 的公开入口是 `SleepSummaryStore`。[Measurements](Sources/Measurements/) 的公开入口是 `HealthMeasurementStore`。各自维护 Queries、Validation 和 Reconciliation，错误由所属 Store 定义。新增独立领域时，在对应目录提供具体的 Store，仓库只依赖它使用的 Store。
- [Baselines](Sources/Measurements/Baselines/) 负责个人基线校验、读取和替换。基线随测量窗口一起提交，不能由外部单独写入。
- [Trends](Sources/Measurements/Trends/) 管理每日趋势，[Sync](Sources/Measurements/Sync/) 管理每项指标的同步游标。`HealthMeasurementStore.apply(_:for:in:timeZone:projectingFrom:project:)` 暂存未完成的页和锚点，最后一次提交测量、日值、基线和游标。空增量保留历史，完整空窗口清除对应数据。通过 `trend(for:)` 在一次读取中取得日值和基线。
- [Persistence/Database](Sources/Persistence/Database/) 只处理共享数据库的生命周期和事务。内部 `HealthDataStore` 延迟打开数据库，`HealthDatabase` 在同一个 ModelActor 上执行同步读取和提交，发生错误时回滚。领域查询和写入不要挂到这两个类型的扩展上。SwiftData 模型与上下文留在事务内。
- [Persistence/Container](Sources/Persistence/Container/) 设置完整文件保护、排除备份并关闭 CloudKit。保持已发布的存储路径。
- [VersionedSchema](Sources/VersionedSchema/) 按 V1 至 V7 分目录维护版本模型，[Migrations](Sources/VersionedSchema/Migrations/) 管理版本顺序和迁移阶段。更新 schema 时保留已发布版本，并测试从现有文件升级。

## 数据与验证

- `SleepSummaryStore` 以摘要结束时间在指定时区的公历日期为唯一键，同一醒来日的摘要整体替换。`count()` 统计所有睡眠摘要行。对于独立的睡眠摘要保存请求，即使调用任务已取消，也应尝试写入通过校验的数据。
- V7 只保留当天主睡眠的完整分期。最近窗口的同步须在同一事务中提交摘要、分期和游标。跨日、时区变化或当天睡眠删除后清除旧分期。更早历史回填只更新摘要及独立游标。V6 升级后保留原游标，通过 `needsSession(forWakeDayContaining:timeZone:)` 判断是否需要补齐当日分期。
- 对已完整读取的睡眠窗口调用 `replace(_:from:through:timeZone:)`。首尾醒来日均纳入同一笔事务，窗口内未出现的日期会删除旧摘要。批量对账在提交前检查取消，查询失败时不要提交空数组。
- 心率和静息心率使用 BPM，HRV 使用 SDNN 毫秒，血氧使用 0 到 1 的比例，呼吸频率使用每分钟次数，VO₂ Max 使用正数 mL/kg/min。只为已成功读取的完整窗口调用 `HealthMeasurementStore.replace(_:for:in:baseline:)`，空批次清除该指标窗口内的旧记录。缺少基线时删除旧值。以结束时间匹配左闭右开区间，HealthKit UUID 与序号共同标识该指标的一次测量。
- VO₂ Max 沿用 `metricRawValue` 隔离的测量、日值、基线与游标。90 个本地日内，最近测量日不计入基线有效天数。`TodaySnapshotStore` 的加密启动预览按同一窗口校验 VO₂ Max 读数，其他指标保留原有有效期。
- [包测试](Tests/AAMStoragesTests/) 按领域、共享数据库和迁移分组，临时数据库目录由 Support 管理。使用 iOS 模拟器测试写入、回滚、清理和重开。改存储路径或保护选项时在真机验证锁屏和解锁后的恢复。
