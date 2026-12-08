# AAMStorages

通用约定见[仓库根 AGENTS.md](../../AGENTS.md)。[HealthDataStore](Sources/HealthDataStore.swift) 是本地存储入口。[Sleep](Sources/Sleep/) 维护睡眠摘要读写，[HeartRate](Sources/HeartRate/) 维护心率与 HRV 读写。[Persistence](Sources/Persistence/) 负责数据库事务与文件保护，所有版本的模型和迁移计划集中在 [VersionedSchema](Sources/Persistence/VersionedSchema/)。

[包测试](Tests/AAMStoragesTests/) 按 Sleep、HeartRate 和 Persistence 分组，临时数据库目录由 Support 管理。

- 对于独立的睡眠摘要保存请求，即使调用任务已取消，也应尝试写入通过校验的数据。写入失败时回滚本次事务，并向调用方抛出错误。
- 存储延迟打开数据库，通过 `ProtectedModelContainer` 设置完整文件保护、排除备份并关闭 CloudKit。
- `HealthDataStore` 以摘要结束时间在指定时区的公历日期为唯一键，同一醒来日的摘要整体替换。更新 schema 时保留已发布版本，并测试从现有文件升级。
- `sleepSummaryCount()` 直接统计库中所有睡眠摘要行。醒来日唯一键保证每个有摘要的日期只计一次。
- 对已完整读取的睡眠窗口调用 `replaceSummaries(_:from:through:timeZone:)`。首尾醒来日均纳入同一笔事务，窗口内未出现的日期会删除旧摘要。批量对账在提交前检查取消，查询失败时不要提交空数组。
- 心率使用 BPM，HRV 使用 SDNN 毫秒。只为已成功读取的完整窗口调用 `replaceMeasurements(_:for:in:)`；空批次清除该指标窗口内的旧记录。以结束时间匹配左闭右开区间，HealthKit UUID 与序号共同标识该指标的一次测量。
- 使用 iOS 模拟器测试写入、回滚、清理和重开。改存储路径或保护选项时在真机验证锁屏和解锁后的恢复。
