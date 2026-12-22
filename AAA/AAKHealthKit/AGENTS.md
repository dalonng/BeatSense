# AAKHealthKit

通用约定见[仓库根 AGENTS.md](../../AGENTS.md)。本包负责只读 HealthKit 接入，向调用方返回 `AANModels` 值类型。

- `Sources/AppleHealth/` 包含 `AppleHealthClient`、系统错误映射和 `HealthKitDataSource` actor。调用方通过 `@Dependency(\.appleHealthClient)` 获取客户端。生产环境的客户端共享同一个数据源 actor，由它按需创建一个 `HKHealthStore` 供授权、查询和监听使用。
- `Sources/Authorization/` 管理多窗口授权请求。`AppleHealthReadScope.measurements` 对应六项定量指标（含以 mL/kg/min 读取的 VO₂ Max），`.samples` 加上睡眠分析，`.all` 再包含可选的出生日期。`.heartRate`、`.sleep` 和 `.dateOfBirth` 用于单项请求。可见性检查、限时授权和变更监听仅针对样本。
- `AppleHealthClient.ageInMonths(asOf:timeZone:)` 按指定时区的公历日期返回完整月龄，出生日期不可见或无效时返回 `nil`。出生日期仅在数据源内用于换算，不持久化、不记录到日志。
- `Sources/Queries/` 包含独立的心率和睡眠查询。最近一次心率以 BPM 返回。睡眠查询保留跨界样本的原始起止时间和分期，过滤卧床记录。
- `AppleHealthClient.sleepChanges(in:calendar:since:refreshWakeDays:)` 通过睡眠锚点读取变更，按本地醒来日对账。`MainSleepSession` 合并重叠分期，每天选实际睡眠最长的一段，时长相同时取较晚醒来的一段。近期批次返回摘要、当天完整分期及最近 30 个醒来日的主睡眠睡着区间。`refreshWakeDays` 将冷启动需要的日期或缺少分期的当天合入受影响日期。更早的历史回填只返回摘要。
- `AppleHealthClient.measurements(for:in:)` 直接读取指定指标的可见样本。查询下界取请求起点与系统限时授权起点的较晚值。先读取与区间重叠的父样本，再展开数量序列，保留结束时间落在左闭右开区间内的测量。结果按结束时间降序，同时间按父 UUID、序号升序。
- `AppleHealthClient.measurementChanges(for:in:since:)` 通过独立锚点和稳定谓词分页读取变更。区分空增量与无可见样本的完整窗口。锚点归档和解档留在本包，变化只携带领域值和父 UUID。
- 修改查询、单位或授权类型后运行 `AAKHealthKit` 包测试。时间限制、撤回读取权限和合并心率样本按 [README](../../README.md#verify-apple-health-on-a-device) 在真机验收。
