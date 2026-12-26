# BeatSense 设计指南

**红色心形和四色圆环把桌面图标、启动页、授权引导与 Today 联系起来。** 心形呼应心率，四段圆弧取自静息心率、HRV、血氧和呼吸频率的色系。进入 Today 后，同一指标在卡片、详情和 Trends 中应保持相同的颜色、符号和单位。读数高低由数值和说明表达。

这里维护跨页面的设计规则。下表记录当前实现，[待统一项](#待统一项)单独列出尚未落地的建议。链接中的资源和 Swift 类型提供颜色与布局的实际取值。

## 颜色的职责

| 使用场景 | 用户需要识别什么 | 取色入口 |
| --- | --- | --- |
| App Icon、启动标志 | BeatSense 品牌 | [图标图层](BeatSense/Resources/BeatSense.icon/Assets) 和 [LaunchMark](BeatSense/Resources/Launch.xcassets/LaunchMark.imageset/LaunchMark.svg) |
| 根 Tab、通用操作、链接 | 当前选项和可用操作 | [AppColors](AAA/AAODesignSystem/Sources/AppColors.swift) 的 `tint` 为系统蓝，`link` 为系统链接色 |
| Today、详情、Trends | 正在查看哪个指标 | [TodayHealthMetric.tintColor](AAA/AAGComponents/Sources/Health/Extensions/TodayHealthMetric+Appearance.swift) |
| Today 个人基线与参考范围 | 读数在相应范围内、偏低或偏高 | [基线状态图标](AAA/AAGComponents/Sources/Health/Extensions/TodayBaselineAssessment+Position.swift)和[参考范围](AAA/AAGComponents/Sources/Today/TodayReferenceReading.swift)使用系统绿、橙 |
| 睡眠分期 | 一段时间属于哪个阶段 | [SleepSample.State.color](AAA/AAGComponents/Sources/Today/TodaySleepStages.swift) |
| 操作反馈 | 操作成功、需要注意或失败 | `AppColors.success / warning / error` 对应系统绿、橙、红，配合文字或符号使用 |

SwiftUI 的 `.foregroundStyle(.tint)` 读取当前视图环境，`.foregroundStyle(AppColors.tint)` 直接指定系统蓝。二者在指标卡片中可能不同。系统色随外观解析，文档保留语义名称，固定色值只用于描述美术资源。

## Today 与图表

### 指标对照

[Today 首页](AAA/AAAFeatures/Sources/Today/Screen/TodayScreen.swift)和 [Trends](AAA/AAAFeatures/Sources/Trends/Screen/TrendsScreen.swift) 均将睡眠置顶，其余指标[共用排列顺序](AAA/AAAFeatures/Sources/Health/HealthCardMetric+Order.swift)。静息心率、睡眠心率和 HRV 在 Today 共用一张卡，Trends 逐项展示独立图表。下表的色名对应标题、符号和数据标记，主要读数沿用正文色。

| 指标 | Today 标题和 SF Symbol | Today 详情 | Trends 近 7 天或 30 天 |
| --- | --- | --- | --- |
| 睡眠 | 正文色标题，青绿 `.teal` · `bed.double.fill` | 当天醒来的主睡眠分期 | 青绿色点线，按醒来日显示主睡眠时长 |
| 静息心率 | 橙 `.orange` · `heart.circle.fill` | 橙色散点 | 橙色点线，每日最后一次读数 |
| 睡眠心率 | 靛蓝 `.indigo` · `moon.stars.fill` | 7 天或 30 天的主睡眠心率中位数 | 靛蓝色散点，按醒来日显示主睡眠心率中位数 |
| 心率变异性 HRV | 紫 `.purple` · `waveform.path.ecg` | 紫色散点 | 紫色散点，按醒来日显示主睡眠期间的中位数 |
| 血氧 | 蓝 `.blue` · `drop.fill` | 蓝色散点 | 蓝色点线，每日最后一次读数 |
| 平均呼吸频率 | 青绿 `.teal` · `lungs.fill` | **系统蓝数据点**，次要色连线 | 青绿色点线，日均值 |
| 心肺适能（VO₂ Max） | 薄荷绿 `.mint` · `figure.run` | [30 天或 90 天日值](AAA/AAAFeatures/Sources/Today/Components/TodayCardioFitnessTrend.swift)，默认 90 天 | 薄荷绿色点线，每日最后一次有效读数 |
| 心率 | 红 `.red` · `heart.fill` | 红色散点 | 红色点线，日均值 |

[指标行](AAA/AAAFeatures/Sources/Today/Components/TodayHealthMetricRow.swift)、[指标详情](AAA/AAAFeatures/Sources/Today/Screen/TodayMetricDetailScreen.swift)和[趋势卡片](AAA/AAAFeatures/Sources/Trends/HealthTrendCard.swift)注入 `.tint(metric.tintColor)`。组件优先读取该值。首页[心率分布](AAA/AAGComponents/Sources/Today/HeartRate/TodayHeartRateDistribution.swift)的进度条也继承心率色，百分比表示过去 7 天各区间的测量次数占比，不能换算为停留时长。

### 图表中的信息层次

Trends 各卡片默认显示近 7 天或 30 天的平均值，并标明该指标有记录的天数。按上表的日值等权计算，缺日不补零。睡眠心率和 HRV 取各晚中位数的平均值，个人基线仍独立计算。点选日期显示单日值或无数据提示，再次点选同一天或切换周期后恢复区间平均值。Today 睡眠心率和心肺适能详情复用趋势图，默认显示所选期间最近一次有记录的日期和值。

| 图表元素 | 当前表现 | 设计意图 |
| --- | --- | --- |
| [通用日内图](AAA/AAGComponents/Sources/Today/TodayMetricDayChart.swift) | 用指标色画散点。空窗口保留时间轴和空状态说明 | 点表示实际测量，单次读数也可见 |
| [趋势图](AAA/AAGComponents/Sources/Trends/HealthTrendChart.swift) | Trends 用指标色实线连接相邻日，跨缺日用同色虚线。睡眠心率和 HRV 只画点。选中日期用次要色竖线 | 用线型区分连续记录和间隔记录，每个睡眠中位数独立显示 |
| [基线与图例](AAA/AAGComponents/Sources/Trends/HealthTrendBaselineLegend.swift) | 静息心率、睡眠心率、HRV 和心肺适能有基线时，常用范围 P10–P90 用指标色 14% 不透明度，中位数用次要色虚线 | 用面积、线型和文字区分范围、中位数与测量值 |
| [呼吸日内图](AAA/AAGComponents/Sources/Today/RespiratoryRate/TodayRespiratoryRateChart.swift) | 连线用次要色 40% 不透明度。数据点和选中竖线用系统蓝。选中点放大，标签用白字，背景为系统蓝混入 15% 黑色 | 选中时仍能从大小、位置、时间和数值识别数据点 |

[呼吸详情](AAA/AAGComponents/Sources/Today/RespiratoryRate/TodayRespiratoryRateReadings.swift)的肺部符号仍用青绿，底色为同色 16% 不透明度。

Today 首页和详情在读数下方用次要文字标出[参考范围](AAA/AAGComponents/Sources/Today/TodayReferenceReading.swift)。血氧为 95%–100%，首页比较最近一次读数，详情比较所选时段的最新读数并显示时间。呼吸频率为成人静息时每分钟 12–20 次，首页和详情比较今日均值，选中图表上的点时单独比较该次读数。

判断以显示精度为准，包含两个端点。范围内显示绿色「正常」与对勾，范围外显示橙色「低于参考范围」或「高于参考范围」与感叹号。状态与个人基线共用[靠右布局](AAA/AAGComponents/Sources/Health/Modifiers/View+TodayReadingStatus.swift)，没有读数时不显示状态。呼吸图选中标签保留蓝底白字。这里的「正常」仅表示符合对应参考范围。

[静息心率、睡眠心率、HRV、血氧、呼吸频率和心肺适能详情](AAA/AAGComponents/Sources/Today/TodayMetricAbout.swift)与睡眠详情共用[说明卡片](AAA/AAGComponents/Sources/Health/HealthAboutCard.swift)。卡片上方的文档图标沿用指标色，标题与页面名称一致。正文下方提供原文链接。说明独立于图表的加载状态，无读数时也可查看。

### 缺测与区间的表达

参考 [Big Excel Energy 的缺测与不确定性图例](https://bigexcelenergy.com/dataviz-handbook/chart-types/ranges-and-missing-data/)。先说明一个点代表哪次测量或哪一天的统计值，再决定能否连线。图形、选中摘要和 VoiceOver 应表达同一段时间、同一类数据。下表为设计规则，尚未落实的交互与文案见[待统一项](#待统一项)。

| 场景 | 绘制与解读规则 |
| --- | --- |
| 日内散点 | 心率、静息心率、HRV 和血氧保留实际测量时间。单点也可见，不按固定频率补点。密集窗口[按时间分桶](AAA/AACUseCases/Sources/Today/IntradayHealthTimeline.swift)保留实测极值和末次读数，图上点数不能代替样本数。 |
| 呼吸频率 | 只在同一连续段内画实线。以本地整点为界。若两点之间有完整的一小时无记录（如 08:00–09:00），就断线。10 分钟是显示点的最小间距，不能据此推断漏测。今日均值用抽稀前的有效样本计算，选中标签只解释单次读数。 |
| 逐日趋势 | 按本地日历判断日期是否相邻，兼容夏令时。Trends 折线只连接所选 7 天或 30 天内的记录，首个点之前和末个点之后留白。缺日不补点，点选时显示该日和无记录提示，不跳到邻日。VO₂ Max 保留原日期，不向后沿用。Today 心肺适能详情遇到缺日仍断线。 |
| 零值与空白 | 依照[指标校验](AAA/AANModels/Sources/Health/History/TodayHealthMetric+Validation.swift)保留有效的零值。无记录不参与平均，不以零、个人基线或插值代替。尚未到来的时段留白，读取失败单独提示，不从空白推断设备或授权状态。 |
| 个人基线 | 色带表示可比历史日值的 P10–P90，水平虚线表示 P50。整张图共用一组[个人基线](AAA/AACUseCases/Sources/Today/CalculateTodayPersonalBaseline.swift)，色带可以覆盖缺日，但不代表该日有测量。切换显示周期时保留实际[基线窗口](AAA/AANModels/Sources/Health/Baselines/PersonalHealthBaseline.swift)，不能用图中记录天数代替基线的有效天数。 |
| 参考范围与估计误差 | 血氧和呼吸频率沿用有来源的参考范围。个人常见范围描述历史波动，不能解释为医学阈值或置信区间。只有来源提供估计上下限和统计含义时，才画误差带或误差棒，并注明含义和单位。不得为 VO₂ Max 自行推算误差带。 |

**跨缺日的虚线。** Trends 折线图中，两次记录之间缺少一天或多天时，用指标色虚线连接两端。仅在图中出现这种连线时显示图例「虚线仅连接有记录的日期」。次要色的 P50 水平虚线仍表示个人基线。连接段不能单独选中，不生成插值，也不作为读数参与统计或 VoiceOver 朗读。

### Today 个人基线

静息心率、睡眠心率和 HRV 在主数值右侧把差值和小单位排成一列。相对个人基线 P50 的差值居中显示在单位正上方，单位与主数值的文字基线对齐。Today 隐藏 P50 数值。正负号始终保留实际方向，静息心率或睡眠心率降低、HRV 升高用浅绿色，反向用橙色。差值最多保留一位小数，舍入为零时用次要色显示 `0`。VoiceOver 保留「较基线」和相应单位。

睡眠心率显示当天醒来的主睡眠心率中位数，单位沿用心率。缺少当天可比读数时显示空状态。点击进入[睡眠心率详情](AAA/AAAFeatures/Sources/Today/Screen/TodaySleepHeartRateDetailScreen.swift)，与 Trends 共用按醒来日绘制的趋势图。

心肺适能显示近 90 个本地日的最近一次有效测量，读数下方标注测量时间，跨日时附带日期。主数值保留一位小数，单位为 mL/kg/min。差值显示相对个人基线中位数的百分比，颜色和状态方向与 HRV 一致。详情默认选取区间内最后一次有记录的日期。

HRV 主数值为当天醒来的主睡眠中的 SDNN 中位数。最近一次单独测量值和时间位于标题行右侧、导航箭头左侧，跨日时附带日期。辅助字号下移到标题下方纵向排列。缺少当天睡眠中位数时，最近一次读数作为主数值并明确标注，标题行只保留时间，不显示差值或状态图标。详情图展示所选时段的单次 SDNN 读数，不套用主睡眠中位数的基线带。

[基线状态](AAA/AAGComponents/Sources/Today/TodayBaselineStatusView.swift)按个人常见范围 P10–P90 判断，包含两个端点。范围内的状态在简体中文、繁体中文和日语中显示为「正常」，韩语显示为「정상」，英语、德语、西班牙语和法语显示为「Normal」。状态文字与右侧图标同色，差值仍按相对 P50 的方向着色。

| 状态 | 静息心率、睡眠心率 | HRV 睡眠期间中位数、心肺适能最近读数 | SF Symbol |
| --- | --- | --- | --- |
| 正向 | 偏低 | 偏高 | 绿色，按读数方向用 `arrow.down.circle.fill` 或 `arrow.up.circle.fill` |
| 需留意 | 偏高 | 偏低 | 橙色 `exclamationmark.circle.fill` |
| 范围内 | 范围内 | 范围内 | 无圆圈的绿色 `checkmark` |

正向差值、箭头和范围内的对勾共用同一浅绿色。浅色模式使用系统绿，深色模式混入 30% 主文字色提亮。橙色差值和感叹号分别混入 40% 和 20% 主文字色以增强对比度。

共用卡片内，状态说明和图标靠右，图标靠最右。宽度不足时，状态另起一行靠右对齐。若主数值和单位列仍无法并排，保留带单位的主数值，差值移至下一行。状态说明供 VoiceOver 朗读。基线积累中或今天无可比读数时不显示图标。图标只描述当前读数与个人基线的比较，不代表长期趋势或医学结论。

### 睡眠

[睡眠卡](AAA/AAAFeatures/Sources/Today/Components/TodaySleepCard.swift)位于首页首位，独立于六项定量指标。床和时长图标用青绿 `.teal`，时段图标用靛蓝 `.indigo`。[两个胶囊](AAA/AAGComponents/Sources/Today/TodaySleepMetrics.swift)各用对应颜色的 15% 不透明度作为底色。

Trends 按本地醒来日绘制主睡眠时长，计入跨夜片段，排除清醒、采样空白和单独小睡。只对有记录的夜晚按秒求平均，再沿用 Today 的小时、分钟格式。跨缺日用虚线连接，整个区间无记录时显示空状态。

已核对的主睡眠时长低于 [NSF 每日建议范围](https://www.thensf.org/sleep-duration-recommendations/)下限时，时长胶囊改用橙色和 `exclamationmark.circle.fill`，VoiceOver 朗读「主睡眠时长低于建议范围」。比较使用实际睡着秒数，显示时舍去不足一分钟的尾数。冷启动预览、无样本和读取失败时不显示不足提示。

[睡眠详情](AAA/AAGComponents/Sources/Today/TodaySleepAbout.swift)的说明卡片显示当前年龄段的建议区间和主睡眠对照结果。年龄不可用时明确标明默认成人范围。展开年龄表可查看全部九档，当前参考行加粗。说明区交代主睡眠不含单独的小睡，并提供 NSF 原文链接。

| 阶段 | 清醒 | 未分期睡眠 | REM | 核心睡眠 | 深度睡眠 |
| --- | --- | --- | --- | --- | --- |
| 首页圆点与详情色块 | 橙 `.orange` | 次要色 `.secondary` | 青 `.cyan` | 蓝 `.blue` | 靛蓝 `.indigo` |

[睡眠时间轴](AAA/AAGComponents/Sources/Today/TodaySleepChart.swift)用分行、阶段名称和时长辅助辨认色块。相接的片段用两端阶段色渐变连接，不透明度为 24%。没有样本的时段保留空白，避免与未分期睡眠混淆。

## 长寿

[长寿页](AAA/AAAFeatures/Sources/Longevity/Screen/LongevityContent.swift)沿用分组背景和内容宽度。[心肺适能年龄卡片](AAA/AAGComponents/Sources/Longevity/FitnessAgeCard.swift)按实际年龄选取白字渐变背景，20–39 岁用蓝紫，40–59 岁用海蓝，60–89 岁用松绿。没有估算结果时用灰蓝。配色参考[中国成人颜色偏好研究](https://doi.org/10.1002/col.22426)和[德国成人颜色偏好研究](https://pubmed.ncbi.nlm.nih.gov/11408728/)，分档和色值由产品定义。心形圆环只作装饰，辅助字号下隐藏。

年龄卡片的比较标签与[健康趋势](AAA/AAAFeatures/Sources/Longevity/Components/LongevityTrendRow.swift)共用[方向和状态色](AAA/AAAFeatures/Sources/Longevity/Components/LongevityComparison.swift)。箭头表示数值升降，等号表示相同。绿色表示正向，橙色表示需留意，灰色表示中性。心肺适能年龄低于实际年龄用绿色下箭头，高于实际年龄用橙色上箭头。≤ 或 ≥ 只表示估算界限，不显示比较标签。

健康趋势沿用睡眠、静息心率和心肺适能的指标色与单位，睡眠规律用靛蓝时钟，心脏点数用粉色闪电心形。各行从 3 个月、30 天、7 天中独立选取前后两段均达到[最低记录天数](README.md#longevity)的最长周期。每段标明实际周期、日均值和记录天数，窄屏与大字号下可上下排列。所有周期都不足时，保留两个三个月区间中已有的均值和天数，提示「记录不足，暂无法对比」，隐藏方向和状态色。无记录时保留空状态。

趋势符号按显示精度比较。心脏点数和心肺适能上升、静息心率和相邻两晚主睡眠中点时差下降标绿，反向标橙。主睡眠平均时长按整分钟比较与 Today 年龄建议范围的距离，靠近标绿、远离标橙。两段都在范围内、距离相同或建议尚不可用时用灰色。VoiceOver 朗读方向与状态，开启「不用颜色区分」时在箭头旁补充状态文字。

## 健康认知

[健康认知](AAA/AAAFeatures/Sources/HealthInsights/Screen/HealthInsightsContent.swift)将「读懂指标」和「睡眠与运动」分别放在一个分组表面上。每行用问题和简答介绍一篇短文，整行可点。心率、HRV、血氧和睡眠沿用 Today 的符号和颜色，运动恢复用靛蓝色，日常活动用薄荷绿。图标外圈只作装饰，辅助字号下列表隐藏图标，为文字留出空间。

[文章详情](AAA/AAAFeatures/Sources/HealthInsights/Screen/HealthInsightDetail.swift)在正文上方展示同一图标和完整问题，正文分段说明具体做法和注意事项。参考资料使用系统链接色，长标题可换行。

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
- **启动标志。** 省略背景和波浪，用 `viewBox="92 48 840 840"` 将圆环居中显示在 120 × 120 pt 画布中。系统启动页与 [LaunchScreen](AAA/AAAFeatures/Sources/App/Screen/LaunchScreen.swift) 共用同一标志和[启动背景](BeatSense/Resources/Launch.xcassets/LaunchBackground.colorset/Contents.json)，浅色为 `#F2F2F7`，深色为 `#000000`。冷启动检查、窗口失焦及返回前台复核已有读数时，只显示启动标志和背景，不显示进度或权限文案。
- **首次引导。** [健康访问引导页](AAA/AAAFeatures/Sources/App/Screen/HealthOnboardingScreen.swift)在暖色背景上使用顶部圆角的系统背景，中央复用启动标志，周围以 Today 的符号和指标色展示可读取的内容。插图为装饰，辅助字号和紧凑高度下缩小。说明可滚动，底部保留系统蓝主按钮。未能确认访问时在此页说明原因和恢复方法，Today 和 Trends 仅展示各自的数据状态。

## 页面与可读性

- **先读数值，再读上下文。** 指标标题使用 `.headline` 和 SF Symbol。[主要读数](AAA/AAGComponents/Sources/Today/TodayMetricValue.swift)使用 `.title` 半粗等宽数字，单位使用 `.subheadline`。时间与补充说明通常使用次要文字。辅助字号下允许标题、时间和徽章换行。
- **用留白和表面区分层级。** 根视图沿用系统背景。Today 和 Trends 使用 `groupedBackground`，卡片使用 `groupedSurface`。[页面](AAA/AAGComponents/Sources/Health/Modifiers/View+HealthPage.swift)内容最大宽度 560 pt，[卡片](AAA/AAGComponents/Sources/Health/Modifiers/View+HealthCard.swift)圆角 16 pt。常规页边距、卡片内边距和卡片间距为 16 pt，相关内容间距常用 8 pt，紧邻说明用 4 pt。复用 [AppSpacing 和 AppPadding](AAA/AAODesignSystem/Sources/AppPadding.swift)。
- **让缺失信息有明确含义。** 区分加载、未连接、无样本、读取失败和基线积累中。缺值不画零点。Today 正在积累基线时，通过[独立信息按钮](AAA/AAGComponents/Sources/Health/Baseline/BaselineInfoButton.swift)打开规则说明，保留整行导航。
- **颜色之外保留线索。** 使用名称、符号、线型、位置和单位。VoiceOver 应能读出时间、指标值及单位，或睡眠阶段及时长。装饰线和重复图形不应打断朗读。

## 待统一项

以下为设计建议，尚未修改产品实现。优先处理会让用户读错时间或数值的情况。

| 场景 | 当前表现 | 目标与验收示例 |
| --- | --- | --- |
| Today 呼吸图点选 | [最近读数查找](AAA/AAGComponents/Sources/Today/RespiratoryRate/TodayRespiratoryRateChart.swift)遍历全图，断线处仍能选中远处的点。分段依据为抽稀后留下的点。 | 先用有效样本判断哪些小时无记录，再抽稀绘图。仅有 07:50 和 10:10 两次测量时，点按 09:00 清除单次读数及其参考状态，提示「该时段无记录」，保留今日均值。另测跨小时抽稀，即使保留 09:02 而隐藏 08:58，08 时仍有记录。 |
| Today 与 Trends 的当日均值 | [日均值](AAA/AACUseCases/Sources/Trends/ReadDailyHealthTrend.swift)只统计到查询截止时，Trends 的区间平均已包含有记录的今天，尚无提示。 | 今日呼吸均值、Trends 当日心率和呼吸均值注明「今日截至目前」。区间平均计入今天时注明「含今日数据，仍在更新」，保留原算法和记录天数。没有可靠截止时间时不写具体时刻。每日末次读数和已结束的主睡眠沿用各自标签。 |
| Today 睡眠分期 | [首页](AAA/AAGComponents/Sources/Today/TodaySleepStages.swift)只列出超过 30 分钟的未分期睡眠，[总时长](AAA/AANModels/Sources/Health/Sleep/SleepSummary.swift)包含所有未分期睡眠。 | 只要有未分期睡眠便列出时长。已分期睡眠 3 小时、未分期 10 分钟、无样本 20 分钟时，首页、详情与 Trends 均计 3 小时 10 分钟。空白处不画阶段或过渡线，不标为清醒。 |
| 趋势图仅有基线 | [趋势卡片](AAA/AAAFeatures/Sources/Trends/HealthTrendCard.swift)允许空状态与基线共存。常见范围的图例只显示数值。 | 仅有基线时明确提示「本期无记录，仅显示个人基线」，不显示均值或比较状态。图例和 VoiceOver 均给出范围、单位及基线窗口，切换周期不把 P50 当成最近读数。 |
| Today 心肺适能详情 | [30 天与 90 天视图](AAA/AAAFeatures/Sources/Today/Components/TodayCardioFitnessTrend.swift)显示最近记录日期和值，没有标出记录天数。 | 例如「近 90 天有 3 天记录」，日期沿用最近记录日。没有测量的日期保留空白，不逐日标记为异常。切到 30 天后按可见日期重新计数。 |

- **统一呼吸频率的数据点。** 让详情数据点继承青绿指标色，与首页和 Trends 对齐。选中状态继续通过放大和竖线表达。若保留蓝色，限定在交互反馈，并单独核对选中标签对比度。

## 维护方式

| 设计变更 | 修改入口 | 一起检查 |
| --- | --- | --- |
| 品牌标志或色板 | App 资源中的 `BeatSense.icon` 与 `Launch.xcassets` | 桌面小图、深色与单色预览、启动页到首屏的过渡 |
| 基础颜色、字级或间距 | `AAODesignSystem` 的通用样式和 `AAGComponents` 的共享视图 | iPhone、iPad，浅色、深色、增强对比度及辅助字号 |
| 指标或睡眠阶段 | `AAGComponents` 的指标外观或阶段映射，`AAAFeatures` 负责把样式传入页面 | Today、详情、Trends、图例、选中和无数据状态，核对多语言与 VoiceOver |
| 缺测、连线或区间 | `AACUseCases` 提供读数与统计口径，`AAGComponents` 绘制和处理选中，`AAAFeatures` 决定默认摘要 | 核对[呼吸分段](AAA/AAGComponents/Tests/AAGComponentsTests/RespiratoryRateTimelineTests.swift)、[趋势摘要](AAA/AAGComponents/Tests/AAGComponentsTests/HealthTrendChartTests.swift)和[跨夜睡眠](AAA/AACUseCases/Tests/AACUseCasesTests/Health/ReadDailyHealthTrendTests.swift)。例如 7 天仅有 0 ms 和 51 ms 两个 HRV 日值，均值应为 25.5 ms，记录 2 天，其余 5 天无读数。 |

调整跨页面规则时同步更新本页对应表格。新增例外时注明适用场景和原因。待统一项落地后，将最终表现写回对应章节并移除建议，避免同时维护两套口径。
