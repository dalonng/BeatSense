# AAJServices

通用约定见[仓库根 AGENTS.md](../../AGENTS.md)。HealthKit 适配器位于 `Sources/AppleHealth/`。

- App 入口创建 `AppleHealthClient`，其所有操作共享一个 `HealthKitDataSource` actor。数据源按需创建一个 `HKHealthStore`，供授权、查询和监听共用。最近一次心率的读取与 BPM 换算委托给 `AAKHealthKit.LatestHeartRateQuery`。历史同步查询、历史样本单位换算、锚点归档和系统错误映射留在本包，读取接口返回 `AANModels` 值类型。
- `AAKHealthKit.HealthKitAuthorization` 负责查询授权请求状态、发起只读授权和协调多窗口请求。`AAKHealthKit.AppleHealthReadScope.measurements` 对应历史同步的定量指标，`.all` 在这些指标上加睡眠分析。`.heartRate` 和 `.sleep` 用于单项读取。系统授权请求结束后由实际查询结果决定数据可见性。
- Anchored 查询按指标和固定查询下界分页，携带新增的父 UUID、删除 UUID 和下一个锚点。心率与其他多值序列保留每个测量项的时间区间。留存边界由调用方应用。
- `AppleHealthClient.sleepSamples(in:)` 使用共享 store 执行 `AAKHealthKit.SleepSampleQuery`。该查询按时间窗口读取 `sleepAnalysis`，保留跨界样本的原始起止，区分未分期睡眠、核心睡眠、深度睡眠、REM 和清醒，并过滤卧床记录。窗口归属与阶段重叠处理由 Today 用例负责。
- 改查询、单位或授权类型后运行 `AAJServices` 包测试。真机验收包含时间限制、撤回读取权限和合并心率样本。见 [README](../../README.md#verify-apple-health-on-a-device)。
