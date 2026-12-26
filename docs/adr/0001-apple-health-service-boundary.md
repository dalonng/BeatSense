# 0001 Apple Health 系统适配器的模块边界

## 当前决策

**用例读取、同步或持久化健康数据时，必须经过 `AAJServices` 的仓库。** 授权和变更监听也通过仓库完成。

```mermaid
flowchart LR
    AAAFeatures --> AACUseCases --> AAJServices
    AAJServices --> AAKHealthKit
    AAJServices --> AAMStorages
```

`AAAFeatures` 通过 `AACUseCases` 发起健康业务操作。[AACUseCases 的生产 target](../../AAA/AACUseCases/Package.swift) 不直接依赖 `AAKHealthKit` 或 `AAMStorages`，包内只有测试 target 直接使用 `AAMStorages`。

## 仓库与系统边界

| 场景 | [用例入口](../../AAA/AACUseCases/Sources/Health/) | [AAJServices 仓库](../../AAA/AAJServices/Sources/Repositories/) |
| --- | --- | --- |
| 授权 | `PrepareHealthRead` | `HealthAuthorizationRepository` |
| 前台监听 | `ObserveHealthChanges` | `HealthChangeRepository.shared` |
| 定量指标 | `SynchronizeMeasurementHistory` | `HealthMeasurementRepository` |
| 睡眠 | `SynchronizeSleepHistory` | `SleepSummaryRepository` |
| 睡眠时长建议 | [`ReadSleepRecommendation`](../../AAA/AACUseCases/Sources/Today/ReadSleepRecommendation.swift) | `HealthAuthorizationRepository`、`SleepSummaryRepository` |
| 长寿 | [`ReadLongevity`](../../AAA/AACUseCases/Sources/Longevity/ReadLongevity.swift) | `HealthAuthorizationRepository`、`LongevityRepository` |
| 首屏预览 | `RefreshHealthHistory` | `TodaySnapshotRepository` |

### 系统接入

BeatSense 只读心率、静息心率、血氧、呼吸频率、HRV（SDNN）、心肺适能（VO₂ Max）、睡眠分析和可选的出生日期。长寿页还可按需读取生理性别和体力消耗。[App target](../../Tuist/ProjectDescriptionHelpers/AppTarget.swift) 配置 HealthKit entitlement 和 `NSHealthShareUsageDescription`。App Store Connect 校验此应用时还要求 `NSHealthUpdateUsageDescription`，其文案说明只读用途。授权请求始终传入 `toShare: []`。

需要访问 HealthKit 的仓库通过 `@Dependency(\.appleHealthClient)` 获取 [AAKHealthKit 的 AppleHealthClient](../../AAA/AAKHealthKit/Sources/AppleHealth/AppleHealthClient.swift)。生产环境共用同一个 `HealthKitDataSource` actor，由它按需创建 `HKHealthStore`。

### 开发面板的请求统计

开发构建由 `AppBootstrapper` 在窗口创建前安装进程级计数器。窗口、标签页或仓库的调用次数无法反映合并、分页和重试后的实际请求量，因此 [AAKHealthKit](../../AAA/AAKHealthKit/Sources/AppleHealth/HealthKitRequest.swift) 在向系统提交请求前计数。任务局部值传递请求原因，历史回填显式覆盖调度它的前台任务来源。共享查询只在执行方计数，监听仅统计注册。

[开发面板](../../AAA/AABDevelop/Sources/HealthRequests/HealthKitLaunchHistory.swift) 在首轮有效前台同步结束时固定启动次数，后续请求单独累计。同步计数与界面发布、写盘分离，合并通知时保留全部计数。受文件保护的本机缓存最多保存 20 次启动的标识、启动时间和各类调用次数，不记录健康值、权限结果或查询内容。常规构建不安装计数器。详见[统计口径](../../README.md#counting-healthkit-requests)。

### 跨模块数据传递

- `AAKHealthKit` 负责系统查询、错误映射，以及 `HKQueryAnchor` 的归档与解档。
- 仓库在客户端和存储之间传递 [AANModels 领域值](../../AAA/AANModels/Sources/Health/)。游标只包含锚点的归档数据及同步所需的元数据。
- 测量和睡眠两个 Store 共用 [AAMStorages](../../AAA/AAMStorages/Sources/) 内的 SwiftData 数据库。持久化模型和上下文留在存储层。

## 从授权到展示

### 1. 读取授权

根页面通过 `PrepareHealthRead` 检查七项历史样本的授权请求状态。点击引导页的「继续」时，`.all` 一起申请六项定量指标、睡眠分析和可选的出生日期、生理性别、体力消耗。访问检查仍只看 `.samples` 中的七项历史样本。升级后仍有 VO₂ Max 样本请求待处理时，用户通过引导页补充授权。出生日期和生理性别属于特征数据，不参与样本可见性、限时授权窗口、变更监听或同步。

窗口激活和本地日期变化时独立更新睡眠建议。系统适配器按公历和当前时区将出生日期换算为完整月龄。用例选择 [NSF 年龄段](https://www.thensf.org/sleep-duration-recommendations/)，年龄不可读时采用成人区间。睡眠功能只保留推荐结果，出生日期、月龄和对照结果均不进入存储或遥测。此路径的失败不影响睡眠会话或其他指标。

升级后仍有可选请求待处理时，睡眠详情可单独申请出生日期，长寿页可按分区补充申请。`.longevityProfile` 请求出生日期和生理性别，用于估算心肺适能年龄。缺少可匹配资料时不估算。`.physicalEffort` 请求体力消耗样本，用于计算心脏点数。已在引导页处理过的请求不会在长寿页重复弹出。

系统处理过请求后，`HealthAuthorizationRepository.hasReadAccess()` 先检查限时授权起点，若没有，再用一次多类型查询查找任意日期的一个可见样本。两者满足其一即可进入。查询不保存样本。[HealthKit 无法区分完全授权与拒绝读取](https://developer.apple.com/documentation/healthkit/authorizing-access-to-health-data)，因此完全授权但没有样本时也停留在引导页，提示检查权限或等待记录。单项为空继续由各卡片处理。

### 2. 窗口调度与监听

每个窗口的 `AppViewModel` 持有 `HealthRefreshCoordinator`，由 [AppScreen](../../AAA/AAAFeatures/Sources/App/Screen/AppScreen.swift) 管理任务。

- **首次加载、重新激活、跨日或切换时区**时，窗口调用 [RefreshHealthHistory](../../AAA/AACUseCases/Sources/Health/RefreshHealthHistory.swift) 核对各类型。
- **收到前台变更通知**时，窗口合并变更类型。若日期和时区未变，只核对受影响的类型。

活跃窗口共享七项历史样本的 `HKObserverQuery`。仓库只转发变更类型 `Set<HealthChange>`，最后一个订阅取消时停止系统监听。窗口在长寿页按需读取心脏点数时启动独立的体力消耗监听，变更不进入历史同步。

### 3. 增量同步

首次优先核对含今天在内的 **90 个本地日**，随后按类型从各自的锚点读取增量。`HealthHistoryBackfill` 使用独立游标分页补齐更早的可见历史。

睡眠和各项定量指标可并行同步。多个窗口在同一本地日、相同日历设置下请求同步同一类型时，`HealthSyncQueue` 复用正在执行的任务。

### 4. 计算与提交

每项**定量指标**独立提交，近期同步分为三步。

1. 客户端展开数量序列并转换单位。`HealthMeasurementStore` 将中间页与进度一起暂存。
2. 最后一页合并后，存储层按需调用用例传入的计算逻辑。

   - [ReadDailyHealthTrend](../../AAA/AACUseCases/Sources/Trends/ReadDailyHealthTrend.swift) 生成近 **30 日**的日值，低频的 VO₂ Max 使用完整 **90 日**窗口。
   - `CalculateTodayPersonalBaseline` 分别为静息心率和 HRV 选择达标的最长窗口（此前 28、14 或 7 个完整本地日）计算基线。VO₂ Max 在近 90 日内排除最近测量日，按同来源、同型号的历史日值计算。

3. `HealthMeasurementStore` 将测量、日值、适用的基线和正式游标原子提交。

**睡眠**使用独立事务。客户端用 `MainSleepSession` 按醒来日选取主睡眠，`SleepSummaryStore` 一起提交摘要、当天主睡眠分期和睡眠游标。

| 核对结果 | 本地处理 |
| --- | --- |
| 增量为空 | 保留已有数据 |
| 完整核对后无可见样本 | 清除对应类型在该窗口内的数据 |
| 查询失败 | 按类型报告错误，保留历史数据 |

### 5. 页面读取

Today 和 Trends 通过用例和仓库读取本地数据。若窗口在启动时推迟了同步，首次打开趋势或详情时由窗口补做核对。核对完成后，切换标签页和打开详情复用同步结果。

| 展示位置 | 读取用例 | 数据来源 |
| --- | --- | --- |
| Today 定量卡片 | `ReadTodayHealth` | 已核对的本地测量 |
| Today 睡眠卡与睡眠详情 | `ReadTodaySleep` | 当天同一份 `SleepSession` |
| 日内指标详情 | `ReadHealthTimeline` | 已核对区间内的测量，按需读取 |
| Trends | `RefreshHealthTrends` | 预读已提交的日值、基线与睡眠摘要，随后应用本轮核对结果 |
| 心肺适能详情 | `RefreshHealthTrends` | 已核对的日值与基线 |
| 长寿 | `ReadLongevity` | 通过 `LongevityRepository` 按需查询 HealthKit 当前可见的近六个月记录 |

日期、时区和指标版本匹配且相关读数未过期时，Today 可复用上次成功计算的定量卡片结果。

长寿的半年窗口超出近期核对范围，更早的本地记录可能尚未回填或已不再可见。各分区先核对当前可读起点、探测可见样本并检查游标，再展示[长寿日值缓存](0003-health-history-and-personal-baselines.md#长寿日值缓存)。睡眠复用醒来日对账，查询起点包含前一晚。静息心率和 VO₂ Max 读取完整变更分页，合并受影响的本地日，再从每个日期的完整可见记录选取末次有效读数。体力消耗按最多七天一批重读变化时段。各分区使用独立锚点，刷新和重试无需等待历史回填或修改历史库游标。

## 取舍与演进

### 从页面刷新到窗口调度

早期实现将适配器放在 `AAJServices` 内，由 Today 页面控制查询和监听，减少了初期的工程配置。

随着多个窗口和页面共享数据，系统适配器已拆入 `AAKHealthKit`。窗口各自管理展示状态，仓库共享监听和同步任务，避免各页面重复查询或争用同一游标。

### 首屏预览与数据可见性

卡片、趋势与详情共用已核对的本地历史，但首次回填可能延迟首屏显示。`TodaySnapshotStore` 在 `UserDefaults` 中单独保存加密的卡片快照，供冷启动时预览。

卡片快照只在同一日期和时区内使用。趋势预览从 SwiftData 读取当前图表范围内的历史日值。两者均需通过窗口访问检查，核对前可能短暂显示已删除或不再可见的读数。详情仍需等待同步核对。

## 相关文档与验证

- [ADR 0003 · 健康样本、个人基线与快照](0003-health-history-and-personal-baselines.md)
- [ADR 0004 · 窗口生命周期与通知合并](0004-app-launch-lifecycle.md)
- [README · 系统授权、样本可见性及多窗口真机验收](../../README.md#verify-apple-health-on-a-device)
