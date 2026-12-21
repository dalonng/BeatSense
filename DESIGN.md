# BeatSense 设计指南

**红色心形和四色圆环把桌面图标、启动页与 Today 联系起来。** 心形呼应心率，四段圆弧取自其余四项指标的色系。进入 Today 后，同一指标在卡片、详情和 Trends 中应保持相同的颜色、符号和单位。读数高低由数值和说明表达。

这里维护跨页面的设计规则。下表记录当前实现，[待统一项](#待统一项)单独列出尚未落地的建议。链接中的资源和 Swift 类型提供颜色与布局的实际取值。

## 颜色的职责

| 使用场景 | 用户需要识别什么 | 取色入口 |
| --- | --- | --- |
| App Icon、启动标志 | BeatSense 品牌 | [图标图层](BeatSense/Resources/BeatSense.icon/Assets) 和 [LaunchMark](BeatSense/Resources/Launch.xcassets/LaunchMark.imageset/LaunchMark.svg) |
| 根 Tab、通用操作、链接 | 当前选项和可用操作 | [AppColors](AAA/AAODesignSystem/Sources/AppColors.swift) 的 `tint` 为系统蓝，`link` 为系统链接色 |
| Today、详情、Trends | 正在查看哪个指标 | [TodayHealthMetric.tintColor](AAA/AAGComponents/Sources/Health/Extensions/TodayHealthMetric+Appearance.swift) |
| 睡眠分期 | 一段时间属于哪个阶段 | [SleepSample.State.color](AAA/AAGComponents/Sources/Today/TodaySleepStages.swift) |
| 操作反馈 | 操作成功、需要注意或失败 | `AppColors.success / warning / error` 对应系统绿、橙、红，配合文字或符号使用 |

SwiftUI 的 `.foregroundStyle(.tint)` 读取当前视图环境，`.foregroundStyle(AppColors.tint)` 直接指定系统蓝。二者在指标卡片中可能不同。系统色随外观解析，文档保留语义名称，固定色值只用于描述美术资源。

## Today 与图表

### 指标对照

按 [Today 首页](AAA/AAAFeatures/Sources/Today/Screen/TodayScreen.swift) 排列。静息心率和 HRV 共用一张卡，各自有标题、颜色和详情入口。下表的色名对应标题、符号和数据标记，主要读数沿用正文色。

| 指标 | Today 标题和 SF Symbol | 日内详情 | Trends 近 7 天或 30 天 |
| --- | --- | --- | --- |
| 静息心率 | 橙 `.orange` · `heart.circle.fill` | 橙色散点 | 橙色点线，每日最后一次读数 |
| 心率变异性 HRV | 紫 `.purple` · `waveform.path.ecg` | 紫色散点 | 紫色散点，可比时段的日中位数 |
| 血氧 | 蓝 `.blue` · `drop.fill` | 蓝色散点 | 蓝色点线，每日最后一次读数 |
| 平均呼吸频率 | 青绿 `.teal` · `lungs.fill` | **系统蓝数据点**，次要色连线 | 青绿色点线，日均值 |
| 心率 | 红 `.red` · `heart.fill` | 红色散点 | 红色点线，日均值 |

[指标行](AAA/AAAFeatures/Sources/Today/Components/TodayHealthMetricRow.swift)、[指标详情](AAA/AAAFeatures/Sources/Today/Screen/TodayMetricDetailScreen.swift)和[趋势卡片](AAA/AAAFeatures/Sources/Trends/HealthTrendCard.swift)注入 `.tint(metric.tintColor)`。组件优先读取该值。首页[心率分布](AAA/AAGComponents/Sources/Today/HeartRate/TodayHeartRateDistribution.swift)的进度条也继承心率色，并显示区间和百分比。

### 图表中的信息层次

| 图表元素 | 当前表现 | 设计意图 |
| --- | --- | --- |
| [通用日内图](AAA/AAGComponents/Sources/Today/TodayMetricDayChart.swift) | 用指标色画散点。空窗口保留时间轴和空状态说明 | 点表示实际测量，单次读数也可见 |
| [趋势图](AAA/AAGComponents/Sources/Trends/HealthTrendChart.swift) | 同色点线，缺日断线。HRV 只画点。选中日期用次要色竖线 | 每天的 HRV 可比时段可能不同，避免暗示连续变化 |
| [基线与图例](AAA/AAGComponents/Sources/Trends/HealthTrendBaselineLegend.swift) | 静息心率和 HRV 有基线时，常用范围 P10–P90 用指标色 14% 不透明度，中位数用次要色虚线 | 用面积、线型和文字区分范围、中位数与测量值 |
| [呼吸日内图](AAA/AAGComponents/Sources/Today/RespiratoryRate/TodayRespiratoryRateChart.swift) | 连线用次要色 40% 不透明度。数据点和选中竖线用系统蓝。选中点放大，标签用白字，背景为系统蓝混入 15% 黑色 | 选中时仍能从大小、位置、时间和数值识别数据点 |

[呼吸详情](AAA/AAGComponents/Sources/Today/RespiratoryRate/TodayRespiratoryRateReadings.swift)的肺部符号仍用青绿，底色为同色 16% 不透明度。平均值下的参考说明用系统蓝。Today 中的[个人基线](AAA/AAGComponents/Sources/Today/TodayBaselineStatusView.swift)用次要文字显示差值，主文字说明偏低、范围内或偏高。颜色本身不表示健康结论。

### 睡眠

[睡眠卡](AAA/AAAFeatures/Sources/Today/Components/TodaySleepCard.swift)位于首页首位，独立于五项定量指标。床和时长图标用青绿 `.teal`，时段图标用靛蓝 `.indigo`。[两个胶囊](AAA/AAGComponents/Sources/Today/TodaySleepMetrics.swift)各用对应颜色的 15% 不透明度作为底色。Trends 目前没有睡眠序列。

| 阶段 | 清醒 | 未分期睡眠 | REM | 核心睡眠 | 深度睡眠 |
| --- | --- | --- | --- | --- | --- |
| 首页圆点与详情色块 | 橙 `.orange` | 次要色 `.secondary` | 青 `.cyan` | 蓝 `.blue` | 靛蓝 `.indigo` |

[睡眠时间轴](AAA/AAGComponents/Sources/Today/TodaySleepChart.swift)用分行、阶段名称和时长辅助辨认色块。相接的片段用两端阶段色渐变连接，不透明度为 24%。没有样本的时段保留空白，避免与未分期睡眠混淆。

## 品牌与启动

App Icon 和 LaunchMark 使用同一组心形、心电线与圆弧。以下固定 SVG 填色参考 Today 和 Trends 的动态指标色。圆弧长度保持不变，不表示测量值、达成进度或健康状态。

| 图层 | 元素 | 图标与启动标志共用填色 | 配色参考 |
| --- | --- | --- | --- |
| 08 | 心形 | `#FF4254` | 心率 · 红 `.red` |
| 09 | 心电线 | `#F1FFFC` | 保留近白色，突出波形 |
| 04 | 左上圆弧 | `#FF9232` | 静息心率 · 橙 `.orange` |
| 05 | 右上圆弧 | `#BB68F6` | HRV · 紫 `.purple` |
| 07 | 左下圆弧 | `#318BFF` | 血氧 · 蓝 `.blue` |
| 06 | 右下圆弧 | `#17BEB1` | 呼吸频率 · 青绿 `.teal` |

- **共用轮廓。** 图标以 `(512, 468)` 为圆心，四段圆弧等长、等宽，缺口位于上、右、下、左。修改图标的 04–09 层时，按路径 `id` 同步核对 `LaunchMark.svg` 的 `d` 和 `fill`。
- **桌面图标。** [Icon Composer](BeatSense/Resources/BeatSense.icon/icon.json) 的浅色外观（Light）从近白色 `#F8FAFF` 渐变至浅蓝色 `#DFE8FF`。深色外观（Dark）沿用系统深色渐变，心电线设为 `Fill → None`，保留 SVG 原色，避免自动套用浅色背景渐变。
- **底部波浪。** 两种外观共用三层波浪，呼应睡眠图表的靛蓝与蓝色。后层左峰用 `#544CB8`，中层右峰用 `#2872CA`，前层用深蓝 `#203469`。左右波峰与相邻圆弧错开色相，缩小后仍能看清圆环。以上色值均为 sRGB，阴影和半透明效果会影响最终观感。
- **启动标志。** 省略背景和波浪，用 `viewBox="92 48 840 840"` 将圆环居中显示在 120 × 120 pt 画布中。系统启动页与 [AppScreen](AAA/AAAFeatures/Sources/App/Screen/AppScreen.swift) 的启动覆盖层共用同一标志和[启动背景](BeatSense/Resources/Launch.xcassets/LaunchBackground.colorset/Contents.json)，浅色为 `#F2F2F7`，深色为 `#000000`。

## 页面与可读性

- **先读数值，再读上下文。** 指标标题使用 `.headline` 和 SF Symbol。[主要读数](AAA/AAGComponents/Sources/Today/TodayMetricValue.swift)使用 `.title` 半粗等宽数字，单位使用 `.subheadline`。时间与补充说明通常使用次要文字。辅助字号下允许标题、时间和徽章换行。
- **用留白和表面区分层级。** 根视图沿用系统背景。Today 和 Trends 使用 `groupedBackground`，卡片使用 `groupedSurface`。[页面](AAA/AAGComponents/Sources/Health/Modifiers/View+HealthPage.swift)内容最大宽度 560 pt，[卡片](AAA/AAGComponents/Sources/Health/Modifiers/View+HealthCard.swift)圆角 16 pt。常规页边距、卡片内边距和卡片间距为 16 pt，相关内容间距常用 8 pt，紧邻说明用 4 pt。复用 [AppSpacing 和 AppPadding](AAA/AAODesignSystem/Sources/AppPadding.swift)。
- **让缺失信息有明确含义。** 区分加载、未连接、无样本、读取失败和基线积累中。缺值不画零点。Today 正在积累基线时，通过[独立信息按钮](AAA/AAGComponents/Sources/Health/Baseline/BaselineInfoButton.swift)打开规则说明，保留整行导航。
- **颜色之外保留线索。** 使用名称、符号、线型、位置和单位。VoiceOver 应能读出时间、指标值及单位，或睡眠阶段及时长。装饰线和重复图形不应打断朗读。

## 待统一项

以下为设计建议，尚未修改产品实现。

1. **先统一呼吸频率的数据点。** 让详情数据点继承青绿指标色，与首页和 Trends 对齐。选中状态继续通过放大和竖线表达。若保留蓝色，限定在交互反馈，并单独核对选中标签对比度。
2. **用品牌元素衔接启动页和首页。** 可先在 Apple 健康连接引导中试用小尺寸启动标志。保留系统蓝操作和现有指标色，检查品牌标志是否抢占主要读数或被误认成可点击控件。

## 维护方式

| 设计变更 | 修改入口 | 一起检查 |
| --- | --- | --- |
| 品牌标志或色板 | App 资源中的 `BeatSense.icon` 与 `Launch.xcassets` | 桌面小图、深色与单色预览、启动页到首屏的过渡 |
| 基础颜色、字级或间距 | `AAODesignSystem` 的通用样式和 `AAGComponents` 的共享视图 | iPhone、iPad，浅色、深色、增强对比度及辅助字号 |
| 指标或睡眠阶段 | `AAGComponents` 的指标外观或阶段映射，`AAAFeatures` 负责把样式传入页面 | Today、详情、Trends、图例、选中和无数据状态，核对多语言与 VoiceOver |

调整跨页面规则时同步更新本页对应表格。新增例外时注明适用场景和原因。待统一项落地后，将最终表现写回对应章节并移除建议，避免同时维护两套口径。
