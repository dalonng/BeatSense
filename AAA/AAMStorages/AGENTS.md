# AAMStorages

通用约定见[仓库根 AGENTS.md](../../AGENTS.md)。健康历史入口位于 `Sources/HealthHistory/`，睡眠摘要入口位于 `Sources/Sleep/`。

- 健康数据应尽可能保存。对于睡眠摘要等独立的保存请求，即使调用任务已取消，也应尝试写入通过校验的数据。写入失败时回滚本次事务，并向调用方抛出错误。
- 两个存储均延迟打开数据库，通过 `ProtectedModelContainer` 设置完整文件保护、排除备份并关闭 CloudKit。
- `SleepSummaryStore` 以摘要结束时间在指定时区的公历日期为唯一键，同一醒来日的摘要整体替换。变更睡眠摘要格式时维护其独立的版本化 schema。
- 对已完整读取的睡眠窗口调用 `replaceSummaries(_:from:through:timeZone:)`。首尾醒来日均纳入同一笔事务，窗口内未出现的日期会删除旧摘要。批量对账在提交前检查取消，查询失败时不要提交空数组。
- `HealthHistoryDatabase` 串行提交样本、删除和 anchor，核对同步代次和已有 anchor。每个指标完整核对后才开放读取。取消或保存失败回滚当前批次。
- `HealthHistorySchemaV1` 定义磁盘模型。查询按样本结束时间及稳定身份排序。基线保存校验同步代次和样本版本，领域值从持久化模型独立转换。
- 变更 schema 时保持已有数据库可打开。旧 Today 快照由 HealthKit 重新回填，首轮核对通过后清退快照目录。见 [健康样本与个人基线](../../docs/adr/0003-health-history-and-personal-baselines.md)。
- 使用 iOS 模拟器测试写入、回滚、清理和重开。改存储路径或保护选项时在真机验证锁屏和解锁后的恢复。
