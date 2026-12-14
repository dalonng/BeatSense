# AAAFeatures

本文件适用于 `AAA/AAAFeatures/`。通用工程与验证约定见[仓库根 AGENTS.md](../../AGENTS.md)。

## 入口与依赖

- 本包承载所有顶层业务 UI。`Sources/` 下的 `App/`、`Today/`、`Trends/` 各自包含 `Screen/` 和 `ViewModel/`，分别存放本模块的页面和页面级 ViewModel。根 Tab 由 `App/Screen/AppScreen.swift` 管理。`AppViewModel` 从 `@Dependency(\.appleHealthClient)` 取得用于前台监听的健康客户端。
- 业务用例归 `AACUseCases`，不依赖 ViewModel 的业务视图组件归 `AAGComponents`。
- `BeatSenseApp` 配置日志后将 `LoadSleepHistory` 注册到 `LaunchManager`，并把同一个管理器传给各窗口。首个活跃窗口启动任务批次，后续窗口激活和日期或时区变化只通知管理器重新检查睡眠任务。
- 每个窗口的 `AppViewModel` 持有 `HealthRefreshCoordinator` 和两个页面的 ViewModel。`AppScreen` 用 `.task(id:)` 持有前台同步和通知防抖任务。手动刷新、连接和自动同步共用 `RefreshHealthHistory`，切换标签页不取消同步。收到成功提交的指标集合后，Trends 按需从 SwiftData 加载日值快照。
- 页面与导航文案放在本包的 `Resources/Localizable.xcstrings`，使用 Xcode 为 `Bundle.module` 生成的 `LocalizedStringResource` 符号。组件专用译文随组件维护，权限用途文案维护在 App target 的 `InfoPlist.xcstrings`。

## Today

- `TodayViewModel` 在 `MainActor` 上管理页面状态，刷新 ID 由窗口级协调器维护。用例逐项回传结果，通过刷新身份和任务取消状态保护界面。睡眠详情和首页共享当天醒来的 `SleepSession`，按完整主睡眠时段绘制跨夜分期。各定量指标的详情按需读取当前本地日已通过 HealthKit 核对并写入 SwiftData 的样本。即使首页摘要相同，详情也随该指标的新一轮刷新更新。
- 系统授权请求由用户点击连接触发。独立呈现各指标的空样本与查询失败，单项失败时仍展示其他指标。静息心率和 HRV 共用卡片，各自展示个人基线状态，并保留独立的刷新状态。应用重新激活时查询当前可见的健康样本。见 [健康样本与个人基线](../../docs/adr/0003-health-history-and-personal-baselines.md)。

## 验证

- 修改 Today 状态流时，在现有 iOS 模拟器上运行 `AAAFeatures` 包的 Swift Testing suite。直接用 `xcodebuild` 跑包测试时，传入 `STRING_CATALOG_GENERATE_SYMBOLS=YES`。页面验收重点覆盖显式连接、空样本、部分失败和取消后的状态。
- 系统授权和真实样本行为按 [README 的真机验证步骤](../../README.md#verify-apple-health-on-a-device)验收。
