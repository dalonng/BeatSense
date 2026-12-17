# 0001 Apple Health 系统适配器的模块边界

## 当前决策

`AACUseCases` 读取、同步或持久化健康数据时，必须通过 `AAJServices` 的 Repository。用例根据仓库提供的领域值计算日值和基线，由仓库协调 HealthKit 查询与本地存储。

授权和不携带样本的变更通知可以直接使用 `AAKHealthKit`。当前用例通过 `HealthAuthorizationRepository` 检查或请求授权，窗口的 `AppViewModel` 通过 `ObserveHealthChanges` 订阅前台变更类型。窗口合并通知后调用 `RefreshHealthHistory`，实际数据由仓库读取。授权请求完成不能证明样本可读。

`AAKHealthKit` 负责系统授权、监听、查询、单位转换和系统错误映射。生产环境共用同一个 HealthKit store。

客户端通过 `MainSleepSession` 计算每个醒来日的主睡眠。`AAJServices.SleepSummaryRepository` 按醒来日保存 `SleepSummary`，仅为当天的主睡眠保留分期片段。同步成功后，`ReadTodaySleep` 从本地读取 `SleepSession`，首页和详情共享这份结果。`AAJServices.HealthMeasurementRepository` 在同一事务保存测量、每日趋势、个人基线和同步锚点。存储策略见[健康样本与个人基线](0003-health-history-and-personal-baselines.md)。

以下记录最初采用服务包时的背景和取舍。窗口级调度的现行方案见[应用启动与健康同步](0004-app-launch-lifecycle.md)。

## 背景

BeatSense 以 Apple Health 为健康数据源。Today 只读心率、静息心率、血氧、呼吸频率和 HRV（SDNN）。静息心率使用独立的 `.restingHeartRate` 样本，与 HRV 同卡展示，各自显示读数、时间和个人基线比较。工程已通过 Tuist 接入 `AAJServices` 本地包。

## 初始决策

- 将系统适配器放在 `AAJServices/Sources/AppleHealth/`。客户端持有长生命周期的 `HKHealthStore`，在包内构造查询并将样本转换为 `AANModels/Sources/Health/` 定义的可发送值类型。服务与 Feature 都依赖 `AANModels`，模型包不依赖 HealthKit。
- App 入口共享一个 `AppleHealthClient`。App target 负责 HealthKit entitlement 和权限用途文案。Today 页面决定何时刷新及是否发起授权，`AACUseCases.RefreshTodayHealth` 负责授权流程、查询范围和刷新编排。
- 写入、后台同步和持久缓存按各自产品需求引入。后续的跨指标加载与派生计算由业务层编排。

## 取舍与影响

复用现有 target 可以减少构建配置和依赖边界。目录边界靠代码组织维护。如果其他 target 需要单独引用 Apple Health 适配器，或服务开始需要独立的构建边界，可以保留调用契约并迁移实现。

HealthKit 的读取授权结果按 Apple 的隐私语义处理。查询返回空时，Today 不展示任何样本。界面状态和查询逻辑可单独测试；系统授权与真实数据读取需签名真机验收。

共享客户端合并同时发起的授权请求，系统管理弹窗的生命周期。刷新用例并发发起五个有界查询，分别回传结果并隔离错误。页面离开时取消调用方任务并丢弃过期结果，已提交给 HealthKit 的单次查询可能继续到系统完成。

Today 在前台可见且已进入读数流程时，订阅 `AAJServices` 的样本变更流。服务用 `HKObserverQuery` 监听与读取范围一致的样本类型，回调仅发送变更信号，并在订阅结束时停止查询。Feature 合并连续信号并走原有刷新流程，刷新期间的变更最多排队一次补刷。订阅随页面离开或场景离开前台而取消。

心率使用七天内的可见测量值。HealthKit 的数量序列查询遍历普通样本及合并样本内的测量项，服务逐条统计最近值、算术平均值、最高值、最低值和区间计数。分布以 20 BPM 为一档，240 BPM 及以上共用一档。占比按测量次数计算。详情页与 Today 共用同一次加载结果。时间图最多保留 96 个时间段的实际最低、最高读数和最近值，共不超过 193 个点。服务的内存开销与样本总数无关。

静息心率和 HRV 各查询前 28 个完整本地日及截至本次刷新的当日样本。业务用例分开计算，至少 21 个有效日才显示个人比较。历史日值的中位数是基线，P10 到 P90 是常见区间，百分位在排序后的相邻值之间线性插值。当日值独立于历史窗口。来源和设备以最新有效样本为准，缺失设备标识时使用 HealthKit 提供的产品类型。HRV 对照同一当地四小时段与相近记录时长，当日与历史都使用该口径的日中位数。历史样本在刷新结束后释放，比较结果留在页面状态。磁盘快照继续只保存最近七天内的最新可见样本。
