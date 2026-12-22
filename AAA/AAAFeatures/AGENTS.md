# AAAFeatures

本文件适用于 `AAA/AAAFeatures/`。通用工程与验证约定见[仓库根 AGENTS.md](../../AGENTS.md)。

## 入口与依赖

- 本包承载所有顶层业务 UI。`Sources/` 下的 `App/`、`Today/`、`Trends/` 各自包含 `Screen/` 和 `ViewModel/`，分别存放本模块的页面和页面级 ViewModel。根 Tab 由 `App/Screen/AppScreen.swift` 管理。`AppViewModel` 通过 `ObserveHealthChanges` 订阅前台变更类型。
- 业务用例归 `AACUseCases`，不依赖 ViewModel 的业务视图组件归 `AAGComponents`。
- `BeatSenseApp.init` 同步执行 `AppBootstrapper` 配置日志。各窗口直接挂载 `AppScreen()`，启动时无需单独调度睡眠任务。
- 每个窗口的 `AppViewModel` 持有 `HealthRefreshCoordinator` 和两个页面的 ViewModel。`AppScreen` 用 `.task(id:)` 持有前台同步和通知防抖任务。首次加载、重新激活、跨日或时区变化时通过 `RefreshHealthHistory` 核对数据。变更通知按类型合并并防抖 500 毫秒，同步期间新增的变更留待本轮完成后处理。
- 页面不提供手动同步入口。切换标签页不触发或取消同步。Trends 根据已提交的指标集合从 SwiftData 加载日值和基线。趋势和指标详情中的重试只重读本地数据。
- 页面与导航文案放在本包的 `Resources/Localizable.xcstrings`，使用 Xcode 为 `Bundle.module` 生成的 `LocalizedStringResource` 符号。组件专用译文随组件维护，权限用途文案维护在 App target 的 `InfoPlist.xcstrings`。

## Today

- `TodayViewModel` 在 `MainActor` 上管理页面状态，刷新 ID 由窗口级协调器维护。用例逐项回传结果，通过刷新身份和任务取消状态保护界面。冷启动快照仅用于预览。同步后，睡眠详情和首页共享从 SwiftData 读取的当天主睡眠 `SleepSession`，按完整时段绘制跨夜分期。心肺适能详情通过 `RefreshHealthTrends.read` 读取已核对的 90 日趋势与个人基线，切换 30 日仅筛选日值。其他定量指标的详情通过 `ReadHealthTimeline` 按需读取当前本地日已核对的 SwiftData 样本。即使首页摘要相同，详情也随该指标的新一轮刷新更新。
- 系统授权只由用户点击引导页「继续」或睡眠详情中的补充授权按钮触发。窗口激活和日期变化时读取睡眠建议，首页与详情只对已核对的主睡眠做比较。独立呈现各指标的空样本与查询失败，单项失败时仍展示其他指标。静息心率和 HRV 共用卡片，各自展示个人基线状态，并保留独立的刷新状态。见 [健康样本与个人基线](../../docs/adr/0003-health-history-and-personal-baselines.md)。

## 验证

- 修改 Today 状态流时，在现有 iOS 模拟器上运行 `AAAFeatures` 包的 Swift Testing suite。直接用 `xcodebuild` 跑包测试时，传入 `STRING_CATALOG_GENERATE_SYMBOLS=YES`。页面验收重点覆盖显式连接、空样本、部分失败和取消后的状态。
- 系统授权和真实样本行为按 [README 的真机验证步骤](../../README.md#verify-apple-health-on-a-device)验收。
