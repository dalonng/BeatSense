# BeatSense
BeatSense automatically syncs read-only Apple Health data and displays heart rate, resting heart rate, sleep heart rate, HRV, blood oxygen, respiratory rate, cardio fitness (VO₂ Max) and sleep from local storage. [Longevity](#longevity) reads six months of visible Apple Health records on demand to compare trends and estimate cardio fitness age. Built with SwiftUI, HealthKit and SwiftData.

BeatSense follows the iOS app language setting and supports English, French, German, Japanese, Korean, Simplified Chinese, Spanish and Traditional Chinese.
The Home Screen shows ビートセンス in Japanese, 心律感知 in both Simplified and Traditional Chinese, and BeatSense in all other languages.

The [BeatSense design guide](DESIGN.md) maps brand colors, metric colors and chart styles across the app icon, launch screen, Today and Trends. It also covers layout, accessibility and proposed changes.

## iOS development

Use Xcode 27 and mise for local development. The app targets iOS 27 or later. Today groups resting heart rate, sleep heart rate and heart rate variability (SDNN) on one card. Each metric has its own personal baseline and detail view. Blood oxygen shows the latest visible reading from the past seven days. The heart rate card summarizes the same interval with the latest value, mean, maximum, minimum, and the share of measurements in each BPM range. Heart rate, resting heart rate, HRV, blood oxygen and respiratory rate have charts for the current local day. Tap sleep heart rate to see a 7-day or 30-day chart of nightly medians.

[Cardio fitness](https://support.apple.com/en-us/108790) can have long gaps between measurements. Today shows the latest positive, finite [VO₂ Max](https://developer.apple.com/documentation/healthkit/hkquantitytypeidentifier/vo2max) reading in the verified 90 local dates, including today, with its timestamp and one decimal place in mL/kg/min. If the window is empty, the card says so. Details open on 90 days and can switch to 30 days using the same saved daily values.

The detail pages explain [resting heart rate](https://www.heart.org/en/healthy-living/exercise-and-physical-activity/fitness-basics/target-heart-rates), [how heart rate changes during sleep](https://www.nhlbi.nih.gov/health/sleep/why-sleep-important), [HRV](https://my.clevelandclinic.org/health/diagnostics/21773-heart-rate-variability-hrv) and [blood oxygen](https://www.fda.gov/consumers/consumer-updates/pulse-oximeter-basics) even when the chart has no readings.

Today and the two detail pages show a reference range under each blood oxygen and respiratory rate reading. A green checkmark and “Normal” mean the displayed value falls within that range, including both endpoints. Values outside it show an orange warning with the direction. These comparisons are independent of personal baselines and do not establish a diagnosis. Blood oxygen uses 95% to 100%, a common range for healthy people that may be lower at altitude. The detail page compares the latest reading in the selected time window and shows its time. An empty window has no status, even when Today shows an older reading.

Today and respiratory rate details show the arithmetic mean of all valid readings ending from local midnight up to the refresh time. Each measurement contributes equally, including readings that the chart omits on dense days. Both pages compare the displayed one-decimal average with the [adult resting reference range](https://medlineplus.gov/ency/article/007198.htm) of 12 to 20 breaths per minute. This comparison does not establish whether the person was at rest. The timeline spans local midnight through the hour of the last reading. Starting with the latest reading, it keeps visible points at least 10 minutes apart. A full hour without readings breaks the line. Tap the chart to see the nearest visible point’s measured value, reference range comparison and local time. Tap the same point again to clear the selection. Neither spacing nor selection changes the daily mean. With no readings today, the card shows an empty state, the chart keeps the full-day axis and the page omits the comparison.

For the other four intraday charts, the time picker defaults to D (the full day). `1H` and `12H` show a window ending at the end of the latest reading’s hour today, or the current hour if there are no readings today. Early in the day the window starts at midnight and extends forward to its selected length. The chart reads the selected interval from SwiftData after a successful refresh has checked the measurements against HealthKit. Windows with more than 193 measurements display the low and high readings from each of 96 time intervals and the latest reading. An empty window keeps its time axis. `mise.toml` pins Just, Tuist, SwiftLint, SwiftFormat, and xcbeautify.

[Health Insights](AAA/AAAFeatures/Sources/HealthInsights) offers six short articles on heart rate, HRV, blood oxygen, sleep, exercise recovery and daily activity. Each opens with a question and includes an example, a practical step, a caution and links to the original sources. The articles ship in all eight app languages and work offline. Only opening a source requires a connection. The tab makes no additional HealthKit requests and stores no reading history.

Tap **Continue** on the welcome screen to request read access to the six measurements and Sleep. The same sheet offers optional access to Date of Birth, Biological Sex and Physical Effort. Before showing any tab, BeatSense checks for a limited read grant or one visible sample of any age across the six measurements and Sleep. An upgrade with an outstanding cardio fitness request returns to onboarding for an explicit **Continue** tap. Pending optional requests do not block an existing connection. [HealthKit keeps denial and full access private](https://developer.apple.com/documentation/healthkit/authorizing-access-to-health-data), so even full access with no records can leave the app on this screen.

If no data is visible, tap **Open Settings**. From the main Settings screen, go to **Privacy & Security → Health → BeatSense** and allow access to existing records such as sleep or heart rate. Sharing only the profile or Physical Effort cannot open the tabs. iOS opens Settings via [the app settings URL](https://developer.apple.com/documentation/uikit/uiapplication/opensettingsurlstring) and provides no public link directly to these Health controls. BeatSense checks again automatically when you return. If you have no records yet, return after the first measurement.

Once access is verified, BeatSense first syncs the last 90 local dates, including today. Each type has its own HealthKit anchor in SwiftData. Missing days are valid. On the next day, a valid anchor lets the app check for changes without importing all 90 days again.

After each type finishes its recent sync, BeatSense fills in older history as far back as HealthKit makes it visible for that type. A single low-priority task alternates between types, saving each page and its own anchor together in SwiftData. An interruption or a failed page leaves the last committed page available for the next launch. The app can use more local storage and battery during the first import, particularly for several years of heart rate data. Older readings and sleep summaries stay on the device. No additional authorization or background delivery is required.

Today shows the main sleep session ending on the current local day. Its two badges show time asleep and the first and last recorded sleep times. Gaps of up to 90 minutes can belong to the same session. If several sessions end on the same date, the one with the most time asleep is selected, with the later session winning a tie. An empty result clears the card. A sync or local read failure shows the sleep error state.

Tap the sleep card to see the main sleep ending today, including any part before midnight. The chart shows the wake date, time asleep, sleep period and duration of each recorded stage. It connects consecutive stages and leaves gaps where there are no samples. The chart includes all unclassified intervals, even short ones. The card and chart share the same session read from SwiftData after sync. Opening the chart does not query HealthKit.

Sleep details summarize the [National Sleep Foundation recommendations](https://www.thensf.org/sleep-duration-recommendations/) and show the daily range for the current age group. Expand **All age groups** for all nine ranges. An orange exclamation mark appears on Today only when verified time asleep in the main session falls below the lower bound. Both endpoints are included. The comparison uses recorded seconds and excludes separate naps. It cannot assess total daily sleep or sleep quality.

BeatSense calculates age in completed months locally. If age is unavailable, sleep details identify the default adult range of 7–9 hours. Earlier installations can request the outstanding permission with **Use date of birth from Health** in sleep details. The sleep feature keeps only the recommendation in window memory. It saves no birthday, age, range or comparison in the database or launch preview.

The sleep card lists awake time first, followed by unclassified sleep, REM, core, and deep sleep. The unclassified row appears only when its duration exceeds 30 minutes. Its full duration always counts toward total sleep. Overlapping records count once. An explicit awake interval takes precedence and is excluded from total sleep. A specific sleep stage takes precedence over a generic asleep record. Time with only generic sleep records or with conflicting specific stages contributes to unclassified sleep. Gaps without samples contribute to neither sleep nor awake time.

Trends follows Today’s order, starting with sleep duration, then resting heart rate, sleep heart rate, HRV, blood oxygen, respiratory rate, cardio fitness and heart rate. It shows the last 30 local calendar days by default, including today. Switching to 7 days filters the same readings immediately.

Each Trends card shows the average of its daily values for the selected 7 or 30 days and the number of days with data. Each recorded day counts once, regardless of the number of samples. Missing days are excluded. Tap a date to see its daily value. Tap it again or switch ranges to return to the average. The personal baseline stays independent of the range.

Trends line charts connect consecutive local dates with solid lines. When one or more days are missing between visible points, a dashed line in the metric’s color connects the two readings and a legend explains the gap. Tapping a missing day shows no reading. Sleep heart rate and HRV use dots only. Today’s cardio fitness detail chart leaves gaps between nonconsecutive dates.

The sleep curve groups each main session by local wake date. It includes the portion before midnight and excludes awakenings, gaps and separate naps. For resting heart rate, blood oxygen and cardio fitness, each point is the last reading of the day. Sleep heart rate and HRV use nightly medians. Respiratory rate and heart rate use daily means. Sleep heart rate details in Today still open on the latest recorded night.

Resting heart rate, sleep heart rate and HRV each use the longest qualifying window ending yesterday, independent of how much history is stored. BeatSense tries 28 complete local days with at least 21 comparable days, then 14 with at least 10, then 7 with at least 5. Today and Trends label the 14-day and 7-day results as short-term baselines. A shorter window can change more with each new reading. Both screens return to a longer window as soon as it qualifies. If none qualifies, the app clears any previous baseline and shows the rules.

The median of the selected daily values is the baseline. The 10th and 90th percentiles give the usual range. All four baselines match the HealthKit source bundle identifier and device model (`sourceRevision.productType`). A missing model matches only another missing model. For resting heart rate, each day contributes its last estimate matching the latest usable reading’s source and model.

VO₂ Max uses the 90-day import window. The latest reading selects the source and device model. Its entire local date is excluded from the reference. At least five earlier dates with comparable readings are required, using the last matching measurement per date. Today shows the percentage difference from this median. This personal baseline is independent of date of birth and biological sex.

For sleep heart rate and HRV, Today and Trends group readings by the local wake date of the main sleep. The full recording must fall within continuous sleep. Adjacent sleep stages count together. Awake intervals, gaps and other sleep sessions are excluded. Zero-duration readings count at sleep onset and are excluded at wake-up. Within each metric, readings must match the most recent usable sleep reading’s source and model. HRV also requires durations within 15 seconds of the reference, with zero duration matching only zero duration.

One comparable reading is enough for a sleep median. Each wake date contributes one median to the historical percentiles. Today leaves sleep heart rate empty if there is no matching measurement for today’s main sleep. Daytime measurements still contribute to the ordinary heart rate chart. Apple Health’s resting heart rate is independent of both.

Today shows the latest individual HRV reading and its timestamp next to the navigation chevron. When the sleep median is missing, the latest reading becomes the main value and the timestamp stays in the header. The detail chart still shows all readings for the current calendar day.

Today centers the signed difference from baseline above the unit for each baseline metric. Lower resting or sleep heart rate and higher HRV or VO₂ Max use green. Higher resting or sleep heart rate and lower HRV or VO₂ Max use orange. A difference that rounds to zero appears in gray. Trends shows the baseline values.

All four metrics show the range status on the right. A green checkmark indicates a reading within the usual range, including both endpoints, even when the difference from the median is nonzero. A green arrow points down for resting or sleep heart rate below the range and up for HRV or VO₂ Max above it. An orange exclamation mark flags the opposite cases. These icons compare the displayed value with the personal baseline. They do not indicate a multi-day trend or a clinical assessment. No icon appears until both a baseline and a comparable reading are available.

When Today's personal baseline is available, Trends overlays it on the resting heart rate, sleep heart rate, HRV and VO₂ Max charts. A shaded band marks the current P10–P90 usual range, and a horizontal dashed line in the secondary color marks the current median. For sleep heart rate and HRV, the band and line describe historical nightly medians. Both chart ranges use the same baseline.

Each connected window owns an `AppClock`. It checks local time on activation and listens for system time, calendar and time zone changes while active. A one-shot timer targets the end of the local day, including 23- and 25-hour days. A new day, a different time zone or calendar, or a clock rollback detected between checks clears date-dependent readings in Today, Trends and Longevity before the window refreshes. Navigation and period selections stay in place. An ordinary same-day refresh keeps verified readings visible.

Every activation still checks access. The window skips automatic Today and Trends sync for 60 minutes from the last successful full foreground cutoff on the same local day. The first active window of a new day syncs even across a short midnight gap. A window that stays active refreshes at midnight. There is no background or hourly timer for sync.

A returning window keeps its readings. A new window can defer sync only with a complete Today preview. Missing or expired cards, a changed date context or an interrupted refresh require verification. When only the preview is available, opening Trends or a Today detail starts the deferred sync once. HealthKit changes bypass the launch interval. Partial updates never extend it.

Today and the corresponding Trends read share the same cutoff and calendar, even if the chart opens later. Each Longevity section takes a fresh cutoff when it starts. While active, BeatSense groups `HKObserverQuery` notifications by type and waits 500 ms after the last event. Sleep and HRV notifications check both anchors because either can change a sleep median. A heart rate notification normally checks only the heart rate anchor. If another window has updated the input that this window would reuse, BeatSense includes that input in the refresh. A change to either the verified heart rate samples or the main sleep intervals recomputes sleep heart rate locally. The two tabs share the result in memory for the current local day and time zone. Sleep heart rate has no separate HealthKit type or saved daily series. Once verified, tab changes, details and local chart retries reuse the existing sync while the date context is valid.

For the recent 90-day interval, each quantitative metric saves unfinished pages and their anchors in SwiftData. The next launch resumes from the last saved page. The final transaction publishes the measurements, daily chart values (90 days for VO₂ Max and 30 for other metrics), current baseline when available and final anchor together, then clears the pages. A failed transaction leaves the previous results and progress intact. An old 30-day anchor that cannot cover the 90-day interval triggers a one-time rebuild. Older readings outside the refreshed interval stay on the device.

When upgrading from a version that used local device identifiers, BeatSense reimports the recent 90 days of visible heart rate, resting heart rate and HRV samples once to apply model matching consistently. Other metrics and older history keep their existing anchors.

Before resuming a recent anchor, the app checks the current read boundary and looks for one visible sample in the window. An empty change set keeps the saved days. The first verified sync of respiratory rate, resting heart rate, HRV and VO₂ Max after each launch recalculates local daily means or baselines so that upgrades apply the current rules even without new samples. A successful query with no visible history clears the metric in that window, its daily values, baseline and anchor. This can happen for several reasons, including a lack of samples. If the read boundary or display window requires earlier data, or an anchor becomes unusable, the metric is imported again. Midnight and time zone changes regroup the local days.

Once the window verifies access, Today reads a single encrypted binary property list from `UserDefaults`. The preview covers six measurements, the sleep summary and sleep heart rate. It retains the latest VO₂ Max reading and timestamp along with the available personal baseline comparisons. These can appear before SwiftData opens. The preview requires the same local day and time zone. If only some types remain visible, it may include a reading that has since been removed or made inaccessible until the next verification. The live result replaces changed cards, clears empty or inaccessible readings, and shows errors for failed queries. An unchanged card stays in place. Sleep details wait for the verified local session. Today detail charts wait for verification.

After the access check, each window preloads Trends from committed daily measurements and sleep summaries in SwiftData. Available charts remain visible during the incremental sync. The preview uses the current 30-day axis and keeps overlapping days from the same time zone. A prior day's baseline, a future cutoff and unfinished import pages are excluded. Sleep heart rate has no stored series and loads independently. The preview adds no HealthKit requests and never grants access to detailed readings. A live empty result or error replaces any older values for that metric.

The first completed sync after upgrading seeds the preview. The system can back up preferences containing the ciphertext. The random AES-GCM key is stored separately in Caches with complete file protection and is excluded from backup. If the key is purged or the preview is missing or unreadable, the normal read rebuilds it. Clearing the preview removes both the preference and the key.

SwiftData schema V7 preserves V6 history, checkpoints and anchors. Only the main session ending today retains resolved sleep stages. Earlier nights keep summaries and sync metadata. The sleep repository holds the continuous asleep intervals of the latest 30 wake dates in memory for sleep duration, sleep heart rate and HRV. The first sync with an existing cursor after a cold start rechecks these dates and neighboring nights. Later changes replace the affected dates and update the derived values. If today’s summary lacks stages after migration, the next sync reconciles the affected night without resetting a valid anchor. VO₂ Max uses the existing metric keys and requires no schema migration or reset of other anchors. Once the six measurements finish syncing, Trends reads the successfully saved series and baselines from SwiftData. Switching tabs preserves loaded charts. Returning from the background checks access and applies the same activation schedule.

Run these commands from the repository root.

```sh
./Scripts/setup.sh        # Install the pinned tools and generate the workspace
mise exec -- just open    # Generate the workspace and open it in Xcode
mise exec -- just open-dev # Generate and open the workspace with AABDevelop enabled
mise exec -- just build   # Format and lint all Swift files, then build for iOS Simulator
mise exec -- just upload  # Archive Release, upload the IPA and wait for TestFlight processing
mise exec -- just verify  # Check the generated project file
mise exec -- just test    # Run all package tests on an existing iOS simulator
mise exec -- just lint    # Check Swift code for lint violations
mise exec -- just format  # Format Swift files in place
mise exec -- just audit   # Review committed changes against origin/main
mise exec -- just audit-wip # Review staged and unstaged changes
```

With mise active in your shell, run recipes directly with `just`. Run `mise install` after changes to `mise.toml`. The build, test, archive, and IPA export steps pipe `xcodebuild` output through `xcbeautify` and propagate failures.

The audit recipes require the `codex` CLI on your `PATH` and run it in a read-only sandbox. Pass a branch to `just audit <branch>` to use its local `origin/<branch>` reference as the base. Both recipes use the [cognitive debt review criteria](docs/prompts/cognitive-debt.md).

`Project.swift` assembles the Tuist project from the app settings, target, build settings, and shared scheme in `Tuist/ProjectDescriptionHelpers/`.

Tuist generates the Xcode JSON project configuration at `BeatSense.xcodeproj/project.xcproj`.

### Local Swift packages

`AAA/` contains BeatSense's local Swift packages. `AppPackages.swift` registers their products with the app. Each package maintains its own source, resource, dependency, and test declarations.

The package name prefixes define the architecture order below.

- `AAAFeatures` owns all top-level feature UI, including root navigation, feature screens, screen-level view models, and localized interface copy.
- `AABDevelop` provides the developer dashboard. Run `just open-dev` and tap the hammer in Today to inspect SwiftData, load times, [HealthKit requests](#counting-healthkit-requests) and version information. With the `AABDEVELOP` trait enabled, `AAAFeatures` links `AABDevelop` in both Debug and Release and installs a task-local `TodayLoadTrace` for each refresh. `AACUseCases` has no development trait. It records detailed timings only when a trace is present. `TodayScreen` applies `DevelopDashboardEntry()` and supplies the window’s history through the SwiftUI environment. Run `just open` or `just generate` before distribution to exclude the dashboard and its history. `TodayPerformance` logging remains available.
- `AACUseCases` accesses HealthKit and storage through `AAJServices` repositories. `ObserveHealthChanges` delivers changed types. `RefreshHealthHistory` runs `SynchronizeMeasurementHistory` for each requested metric and `SynchronizeSleepHistory` for sleep. After each sync succeeds, `ReadTodayHealth` and `ReadTodaySleep` build cards from verified local data. `ReadHealthTimeline` and `RefreshHealthTrends` also read only local data.
- `AAGComponents` owns business view components that have no view model dependency, including Today's metric views and heart rate charts. Component-specific translations are bundled with this package.
- `AAJServices.HealthAuthorizationRepository` checks request status and submits explicit read requests. It maps `HealthReadScope` to the system client’s scope and translates authorization errors. It checks for limited access or a visible sample separately from request status.
- `AAJServices.HealthMeasurementRepository` loads each metric’s cursor, queries HealthKit and commits measurements, derived values and the new cursor together. `HealthSyncQueue` shares concurrent syncs across windows for the same type, local day and calendar, including sleep.
- `AAJServices.SleepSummaryRepository.synchronizeHistory()` syncs the most recent 90 wake dates, including the preceding night for the first date, then schedules older pages. Each interval has a separate anchor and sample UUID index for deletions. Corrections recheck affected dates and adjacent nights. `today()` reads the committed `SleepSession?` from SwiftData.
- `AAJServices.LongevityRepository` provides [ReadLongevity](AAA/AACUseCases/Sources/Longevity/ReadLongevity.swift) with six months of daily values. Each section has its own [protected cache](AAA/AAMStorages/Sources/Longevity/LongevityStore.swift) and HealthKit anchor, independent of the history database and Today launch preview.
- `AAKHealthKit` provides its read-only client through `DependencyValues.appleHealthClient`. Authorization, observation, and sample queries across windows and repositories use the same live HealthKit store. The client computes the main sleep session from visible samples and expands quantity series into individual measurements. See the [Apple Health service boundary](docs/adr/0001-apple-health-service-boundary.md).
- `AAKHealthKit.HealthKitTypes.heartRateTypes` groups heart rate, resting heart rate, walking heart rate average, HRV (SDNN), and one-minute heart rate recovery. `AppleHealthReadScope.all` combines the seven history sample types with the Longevity profile and Physical Effort scopes for onboarding.
- `AALObservability` reads the OpenObserve client token and RUM application ID from the app bundle. With a configured token and tracking consent, app launch enables Logs for the `default` organization using `openobserve-production-f2389cc3.up.railway.app` over HTTPS. `Observability.logger` exposes a SwiftLog logger for OpenObserve. Explicitly call `Observability.start()` on the main actor to enable RUM and make `Observability.metrics` and `Observability.events` available. Keep health data and personal identifiers out of telemetry messages, metadata, errors, and event names.
- `AAMStorages` exposes a dedicated store for each domain. The history stores share one protected on-device SwiftData database, excluded from backup. `TodaySnapshotStore` manages the disposable preview separately. Each domain owns its queries, validation and reconciliation. The internal `HealthDataStore` opens the database lazily and `HealthDatabase` serializes reads and transactions.
- `SleepSummaryStore.shared` commits summaries, today’s resolved stages, the index and anchor together via `apply(_:timeZone:scope:today:)`. Older pages never overwrite recent wake dates. `session(forWakeDayContaining:timeZone:)` checks the wake day and time zone. The next recent sync clears obsolete stages after a day or time zone change or deletion.
- `HealthMeasurementStore.shared` saves heart rate and resting heart rate in BPM, HRV in milliseconds (SDNN), blood oxygen as a fraction, respiratory rate in breaths per minute and VO₂ Max in mL/kg/min. Use `apply(_:for:in:timeZone:projectingFrom:allowProjectionReuse:project:)` for full imports and deltas. Read `measurements(for:in:)` for raw samples and `trend(for:)` for daily values and the baseline together. The window includes the start and excludes the end, using measurement end times. Schema V4 adds daily values and cursors, preserving V1 sleep summaries, V2 measurements and V3 baselines.
- `AANModels` defines the shared health value types. Under `Sources/Health/`, heart rate and HRV models live in `HeartRate/`, blood oxygen and VO₂ Max in `Respiratory/`, and sleep stages and summaries in `Sleep/`. `History/` contains cross-metric readings and time series. `Baselines/` contains the personal range, history window and reference conditions.
- `AAODesignSystem` provides design tokens.
- `AAPConfigurations` provides app configuration.
- `AARFoundation` provides SwiftLog backends for Unified Logging and stdout, plus signposts for events and timed operations. Import it to use `#url("https://example.com")` for a non-optional `URL`. The compiler checks that the string literal has an absolute URL and that HTTP and HTTPS URLs have a host.

The project excludes the legacy recording, playback, and translation services, ONNX binaries, SenseVoice transcription, Vocsy screens, and conversation persistence.

The packages require Swift tools 6.4. The application modules are local Swift packages. The root `.package.resolved` records the versions of `swift-log`, `swift-dependencies`, `swift-syntax`, `openobserve-sdk-ios`, and their transitive dependencies.

### Static reference ranges

[HealthReferences](AAA/AACUseCases/Resources/HealthReferences) contains one bundled JSON file per reference. Blood oxygen and respiratory rate use the same bounds in Today, details and explanatory text. Resting heart rate uses its static range only in the explanation. Sleep uses an ordered table of age groups with one `adultDefault` row for unavailable age information.

Update the bounds, unit and source URL together and increment `version` when revising a reference. `schemaVersion` identifies the file format. Keep localized wording and source titles in `AAGComponents` for shared components and `AAAFeatures` for Longevity. Run `mise exec -- just test` to check the bundled data, age boundaries, comparisons and translated placeholders.

`ResolveHealthReference` validates each file once per process. A missing or invalid file affects only the corresponding guidance or estimate. Measurements and personal baselines remain available. A reference update ships with the app and requires no SwiftData migration, snapshot reset or HealthKit resync.

### Longevity

Onboarding includes date of birth and biological sex for cardio fitness age and [Physical Effort](https://developer.apple.com/documentation/healthkit/hkquantitytypeidentifier/physicaleffort) for Heart Points. If a request is still outstanding after an upgrade, Longevity offers **Use Health profile** or **Read Physical Effort** for that section. The fitness age section checks the profile only once there are VO₂ Max readings on at least three dates. Each window keeps the results in memory and clears them when suspended or when the local day or time zone changes.

**Cardio Fitness Age** requires a matching reference group, age 20–89 and VO₂ Max readings on at least three dates in the last six months. BeatSense takes the median of each day’s last valid reading and linearly interpolates between the centers of the corresponding sex’s ten-year age groups in the [FRIEND treadmill reference, Table 3](https://www.sciencedirect.com/science/article/pii/S0025619621006455). The [bundled table](AAA/AACUseCases/Resources/HealthReferences/fitness-age.json) contains laboratory VO₂ peak medians. [Apple Watch estimates](https://support.apple.com/en-us/108790) can differ. BeatSense defines the interpolation, the three-day minimum and the displayed bounds of ≤24 and ≥85. The result cannot establish a diagnosis, cardiovascular risk or a rate of aging.

The card uses actual age to select a blue-violet (20–39), ocean blue (40–59) or pine green (60–89) gradient. Without an estimate it uses slate. A separate badge compares an exact estimate to actual age. A lower estimate is green, a higher one orange and a match gray. Bounds have no badge.

**Health Trends** chooses the longest qualifying pair of adjacent periods for each metric. It tries three calendar months per side, then 30 local days, then 7 local days. The recent period includes today up to the query time. Each row labels the two periods and shows the average and number of recorded days for each. Missing days never count as zero.

Both sides must meet the following [minimum recorded days](AAA/AACUseCases/Sources/Longevity/ReadLongevity.swift). These are product thresholds. Daily metrics require about half the days in each period. Sleep regularity needs adjacent nights, and even the shortest VO₂ Max comparison needs more than one measurement day per side.

| Metric | 3 months | 30 days | 7 days |
| --- | ---: | ---: | ---: |
| Sleep duration, resting heart rate, Heart Points | 45 | 15 | 4 |
| Sleep regularity (days with a midpoint shift) | 30 | 10 | 3 |
| VO₂ Max | 3 | 2 | 2 |

When no pair qualifies, the row shows any available three-month averages and recorded day counts with an insufficient-data message and no comparison symbol. Empty metrics retain their empty state. The period selection uses the same six-month daily values for previews and refreshes. It leaves the fitness age estimate unchanged.

Arrows follow the numeric change. Green marks higher Heart Points or VO₂ Max, lower resting heart rate or smaller sleep midpoint shifts. Orange marks the opposite changes. For average main sleep duration, moving closer to Today’s age-based recommendation is green and moving farther away is orange. Both periods use the same range, including the adult fallback. Equal values, equal distances (including two averages within range) and sleep duration changes without a reference are neutral gray. These colors describe the comparison only.

- Sleep duration counts time asleep in the main session by local wake date. Sleep regularity averages the shortest clock-time difference between the midpoints of main sessions on consecutive wake dates. A shift from 23:50 to 00:10 counts as 20 minutes on the later wake date. Smaller shifts indicate a more consistent schedule.
- Resting heart rate and VO₂ Max use the last valid reading of each local day.
- Heart Points follow [Google Fit’s MET thresholds](https://support.google.com/fit/answer/7619539). Each minute at 3 to under 6 METs earns one point, and each minute at 6 METs or more earns two. BeatSense prorates recorded seconds, splits intervals at local midnight and counts overlaps once at the highest intensity. A day with only lower-intensity activity earns zero.

On a cold launch or return from the background, each section checks its own HealthKit visibility before showing cached values grouped into the current two periods. Values stay visible during the incremental refresh. Each section shows a progress indicator only on a cache miss. The first read, system cache eviction, a calendar or time zone change, an incompatible access window or an invalid anchor may require a rebuild. An empty visible window clears that section’s cache.

While Longevity is visible, a Physical Effort notification immediately triggers an incremental Heart Points refresh. Notifications received during a read are combined into one follow-up pass.

The app saves daily values and sync metadata together in protected local files excluded from backup. Sleep duration and regularity share each main sleep’s duration and local midpoint. A sample ID to wake date index lets edits and deletions update the affected nights and their neighbors. For resting heart rate, VO₂ Max and Heart Points, additions and backfills refresh the affected days. These three caches omit sample IDs, so deletions require rereading that type’s visible six months. The caches contain no sleep stages, raw Physical Effort samples or profile details. The age card uses cached VO₂ Max readings and the currently available profile to calculate an estimate in memory.

### App launch

iOS displays the centered BeatSense mark on a light or dark background using `UILaunchScreen`. Each window keeps the same mark visible throughout the initial access check. Once access is confirmed, the tabs load and Today appears as soon as a preview is available or live loading starts. If the check cannot confirm access, the window shows onboarding and discards the disposable preview. A passive check times out after 15 seconds and offers a retry. The system authorization sheet has no app-imposed deadline.

When a window becomes inactive, the app switcher shows the launch mark and background without a spinner or access message. On return, the mark covers previously visible readings until the access check finishes. A successful check preserves the selected tab and navigation stack.

`BeatSenseApp.init()` runs `AppBootstrapper` synchronously to configure logging. Each window mounts `AppScreen()`. Its `HealthAccessViewModel` creates the `AppViewModel` and its `HealthRefreshCoordinator` on successful verification. A single `RefreshHealthHistory` pass supplies Today and Trends. Sleep sync and measurement sync run concurrently.

`AppViewModel` subscribes through `ObserveHealthChanges`. The coordinator absorbs the first observer callback for a type already being read. Further changes during sync are merged into a follow-up pass after the current one finishes. See [App launch and sync](docs/adr/0004-app-launch-lifecycle.md).

`AAAFeatures.AppDelegate` forwards UIKit launch options from `didFinishLaunchingWithOptions` to `AppBootstrapper` for integrations that require this callback.

### Logging

The bootstrapper skips SwiftLog configuration and OpenObserve startup when `XCODE_RUNNING_FOR_PREVIEWS=1` or `XCTestConfigurationFilePath` is set. Debug uses a `.debug` threshold with Unified Logging and console output. Release uses an `.info` threshold with Unified Logging. When OpenObserve Logs starts successfully, SwiftLog also sends eligible events to its remote handler under the same threshold. Unified Logging marks messages and metadata as private. Console output writes them to stdout in cleartext. The first bootstrap configuration applies for the process lifetime. SwiftLog producers can use `AppLogging.logger(category:)`, and the logger's signpost helpers use the same subsystem and category. Keep health data and personal identifiers out of all log and signpost payloads.

Console output uses UTC ISO 8601 timestamps with fractional seconds. For both backends, per-event metadata overrides logger metadata, which overrides values from the metadata provider.

Set `AppLogging.Configuration.metadataProvider` to supply dynamic metadata at bootstrap. Each backend evaluates the effective provider when it emits an event. A SwiftLog logger can supply its own provider to override the process default.

Both signpost interval helpers propagate the operation's concrete error type. The async helper runs the operation on the caller's actor and supports non-`Sendable` results.

`just build` runs `just format` in place and then `just lint` before generating the project. A lint failure stops the build. Both commands cover the app, Tuist and every local package under `AAA/`, including manifests, macros, tests and packages disabled in the current configuration. They skip SwiftPM's `.build/` and `.swiftpm/` directories.

The app target's `Check Swift Formatting and Lint` phase checks the same Swift files in read-only mode. Both the recipes and the build phase invoke SwiftFormat and SwiftLint through mise so an earlier entry on `PATH` cannot select a different version.

Tuist expands the input paths at generation time. Regenerate the project after adding, moving or removing Swift files. Xcode tracks tool configuration through `Tuist/SwiftCheckConfigs.xcfilelist` and skips the phase when inputs are unchanged. The phase writes `SwiftChecks.stamp` only after both checks pass. A failed check stops the build.

Run `mise exec -- just test` to execute every local package with a test suite. It prefers a booted iOS 27 or later simulator. To choose a device, pass its UDID with `mise exec -- just test <simulator-udid>`. Tests cover observer delivery, cross-window sync, V7 migration and local sleep reads. When testing `AAAFeatures`, `AABDevelop` or `AAGComponents` directly with `xcodebuild`, pass `STRING_CATALOG_GENERATE_SYMBOLS=YES` to generate localized Swift symbols.

### Inspecting SwiftData

In a develop build, open **Today → Hammer → SwiftData Overview**. Expand a metric or Sleep Summaries to see the earliest and latest saved end times and whether recent and backfill anchors are stored. Counts include older history. Staged import pages appear separately until the final page commits. Each metric shows its daily trend count. Resting heart rate, HRV and VO₂ Max also show the valid day count of the saved baseline when available. Sleep shows whether detailed stages are stored.

Expand **Resting Heart Rate** to check why a baseline is still building. For each window ending yesterday, compare the days with readings, days matching the latest source, and days matching both source and model. Only the last count needs to reach the displayed minimum. The 7-day Trends chart includes today, so it starts one day later than the 7-day baseline window. These counts use locally verified readings and exclude staged pages. Refresh the overview after a sync finishes.

Refresh reads the local stores again without starting a HealthKit sync. The overview shows metadata only and excludes the separate Today launch preview.

### Counting HealthKit requests

Open **Today → Hammer → HealthKit Requests** in a develop build. Choose a cold launch by date and time. The startup count runs from process initialization through the first foreground load that finishes without cancellation or replacement, including a load served from the preview. This includes access checks and any onboarding requests before that load. Switch to the entire session to include later calls. Bringing the app back to the foreground or opening a second window keeps the same launch record.

Expand a reason to see the operation, requested type and number of attempts. Each HealthKit authorization call, read boundary lookup, visibility probe, query page, retry, quantity series query, profile read and observer registration counts separately, even when it returns no data or fails. A shared query counts once. Local reads, availability checks, individual samples, observer callbacks and stopping an observer add no requests.

The dashboard keeps up to 20 launch summaries in a protected local cache that iOS may purge. It saves a launch ID, start time and aggregate counters. It collects no sample values, authorization outcomes or query results. Updates are batched, so a force quit can lose the last few calls. Standard builds do not install the recorder.

### Timing Today on launch

In a develop build, open **Today → Hammer → Today Load Times**. Each window keeps the last 20 finished attempts in memory, sorted by start time. The page follows the newest attempt until you select one by start time. Opening it does not query HealthKit or SwiftData. The panel stores timing and operational status only. Closing the window discards its history.

The initial `RefreshHealthHistory` timings start after `PrepareHealthRead` succeeds. When `SynchronizeSleepHistory` succeeds, `ReadTodaySleep` reads the local session. For each quantitative metric, `elapsed` measures the entire query from sync through card projection. The `SynchronizeMeasurementHistory` interval includes queue acquisition, cursor lookup, HealthKit and commit. A commit can run `ReadDailyHealthTrend`. `SwiftData` is the local sample read before `ReadTodayHealth` produces the card. Resting heart rate, HRV and VO₂ Max can run `CalculateTodayPersonalBaseline` twice. The `(trend)` suffix identifies work nested within trend calculation. A `reused` card skips both the local read and projection. Reuse requires the same local day, time zone and metric revision. If another window committed changes or a contributing sample left the rolling seven-day window, Today reads SwiftData again even when the latest delta is empty. Only executed steps with timings appear. Durations overlap and cannot be added to obtain the total. Historical backfill, Trends display queries and detail charts have separate lifecycles.

Filter for `TodayLoad` in Xcode or OpenObserve Logs. The `TodayPerformance` SwiftLog logger emits timings at `info` in both Debug and Release. When OpenObserve Logs is active, the app forwards these events through its standard log handler. The messages contain no sample values or sample timestamps. Match begin, metric and end lines by the per-attempt `id`. Expect one `initial` read when the tabs first open. Later activations and calendar changes trigger `revalidation`. Observer changes trigger `healthChange`. A superseded or cancelled attempt can overlap the next one.

For the initial read, look for `snapshotStore=userDefaultsBinaryPlist`. The `snapshotResult` field distinguishes a hit from a miss. `snapshotReadMs` measures the repository call off the main actor, including key lookup, authenticated decryption, decoding and validation on a hit. Compare cold launches on the same device and build configuration after the first completed sync. Use only hits when comparing preview latency.

On the `TodayLoad end` line, `snapshotMs` reports time from the start of the read to delivery of a cached preview. `snapshotWindowMs` measures the same event from window coordinator creation. Both fields are absent on a cache miss. `totalMs` measures the foreground refresh including snapshot maintenance. `windowMs` starts when the window's coordinator is created and includes any earlier attempts. Neither measures frame rendering. `readyMs` marks the start of live card queries after preparation. `firstResultMs`, `sleepMs` and each metric's time are offsets from the start of this read, including empty and error results. `spreadMs` measures the gap between the first and last card updates.

Each quantitative metric line separates repository synchronization (including HealthKit, trend calculation and persistence) in `syncMs`, SwiftData retrieval in `readMs` and Today summary calculation in `projectMs`. The sleep line reports total elapsed time and outcome. Filter for `SleepSync scope=history` to see cursor lookup, HealthKit and commit times for a shared sleep sync.

### Local signing

Set your Apple Developer Team ID in the Git-ignored `.env.local` file at the repository root.

```dotenv
TUIST_DEVELOPMENT_TEAM=YOUR_TEAM_ID
```

Run `mise exec -- just generate` after changing the Team ID. Simulator builds can run without `.env.local`.

### Xcode Cloud

The **Default** workflow builds the shared `BeatSense` scheme in `BeatSense.xcworkspace` for **Any iOS Device** on pushes to `main`. It cancels superseded builds. Use Xcode 27 with the iOS 27 SDK. The app scheme has no test targets. Run the package tests with `mise exec -- just test`.

After checkout, [ci_post_clone.sh](ci_scripts/ci_post_clone.sh) installs mise through Homebrew if needed and runs [setup.sh](Scripts/setup.sh) to install the pinned tools and generate the workspace. It compares the workspace's SwiftPM lockfile with the committed [package pins](.package.resolved), then runs `mise exec -- just lint` across the repository. Either failure stops the workflow before compilation. When intentionally changing dependencies, regenerate locally and commit the updated pins.

Keep Xcode Cloud build-only and use [`just upload`](#testflight) as the sole TestFlight release path. The Build action uses ad hoc signing. Leave `TUIST_DEVELOPMENT_TEAM` unset in Cloud because BeatSense's `CI_TEAM_ID` is a UUID, unsuitable for `DEVELOPMENT_TEAM`.

Before generating the workspace, Cloud runs the same [next-build.sh](Scripts/next-build.sh) as `just upload`. Tuist reads the result from `TUIST_BUILD_NUMBER` and writes it to `CURRENT_PROJECT_VERSION` for the app's `CFBundleVersion`. Multiple builds can use the same number until the next upload. Apple's [Cloud run number](https://developer.apple.com/documentation/xcode/setting-the-next-build-number-for-xcode-cloud-builds) advances independently. Local development builds default to `1`.

#### Read-only build lookup

Before pushing the hook, configure the workflow for trusted branches only, including manual starts. Workflow scripts can read secrets. Set these variables in the Xcode Cloud environment and keep the App Store Connect private key on the trusted issuer.

| Variable | Value |
| --- | --- |
| `ASC_APP_ID` | Numeric App Store Connect Apple ID for BeatSense |
| `ASC_BUILD_TOKEN_URL` | HTTPS token endpoint without credentials, query or fragment |
| `ASC_BUILD_TOKEN_SECRET` | Bearer credential for this endpoint only. Mark it **Secret**. |

[build-token.sh](ci_scripts/build-token.sh) sends an empty `POST` with `Authorization: Bearer <ASC_BUILD_TOKEN_SECRET>`. The issuer must bind the credential to BeatSense and return HTTP 200 with JSON `{"token":"<JWT>"}`. Sign with ES256, use audience `appstoreconnect-v1`, and set numeric `iat` and `exp` at most 20 minutes apart. The [JWT scope](https://developer.apple.com/documentation/appstoreconnectapi/generating-tokens-for-api-requests) must contain exactly one entry, `GET /v1/builds?filter[app]=<ASC_APP_ID>`, with the numeric ID substituted. The issuer chooses this scope server-side. Apple verifies the signature on the builds request.

Missing settings, a rejected token or a failed lookup stop generation. An empty build history starts at `1`.

### TestFlight

Configure [local signing](#local-signing), create the App Store Connect record for `com.mototo.beatsense` and install Apple's Transporter app. Sign in to Xcode with an account that can sign the HealthKit-enabled app for the configured team. Both archive and IPA export use Xcode's automatic signing. If the Mac has no local distribution identity, the account needs [cloud signing access](https://developer.apple.com/help/account/certificates/cloud-managed-certificates/).

The App Store Connect team API key is used only to look up builds and [upload the IPA](https://developer.apple.com/help/app-store-connect/manage-builds/upload-builds/). Keep the private key outside the repository. Set these variables in the Git-ignored `.env` at the repository root. Mise loads it before `.env.local`, which holds `TUIST_DEVELOPMENT_TEAM`.

```dotenv
ASC_APP_ID=YOUR_NUMERIC_APPLE_ID
ASC_ISSUER_ID=YOUR_ISSUER_ID
ASC_KEY_ID=YOUR_KEY_ID
ASC_PRIVATE_KEY_PATH=/absolute/path/to/AuthKey_YOUR_KEY_ID.p8
```

Relative key paths resolve from the repository root. Run `mise exec -- just upload` to regenerate the workspace without the developer dashboard, archive the current working tree in Release, export a signed IPA and upload it with Transporter. Set `TRANSPORTER_APP_PATH` if Transporter is installed outside `/Applications/Transporter.app`.

Before starting Transporter, `just upload` compares the IPA version and build number with the archive and reruns [the same build number lookup](Scripts/next-build.sh). If the number changed, it keeps the artifacts and stops. Rerun `just upload` to create a fresh archive. It also checks [Build Uploads](https://developer.apple.com/documentation/appstoreconnectapi/get-v1-apps-_id_-builduploads) for the exact iOS version and build number. Only an absent delivery or a [failed upload](https://developer.apple.com/help/app-store-connect/reference/app-uploads/build-upload-statuses/) permits an upload. A query failure stops the release. Run one release at a time because these checks cannot atomically reserve the number.

After Transporter succeeds, `just upload` checks Build Uploads every 30 seconds for up to 30 minutes using the archived iOS version and build number. It succeeds when the upload is `COMPLETE` and its linked build is `VALID`. A processing failure, query error or timeout exits nonzero. To resume waiting without uploading again, run `mise exec -- ./Scripts/wait-for-build.sh <version> <build>`. Check TestFlight for compliance prompts and tester distribution.

[AppTarget.swift](Tuist/ProjectDescriptionHelpers/AppTarget.swift) sets [`ITSAppUsesNonExemptEncryption`](https://developer.apple.com/documentation/bundleresources/information-property-list/itsappusesnonexemptencryption) to `false` because BeatSense and its dependencies use only Apple’s system encryption, including CryptoKit for the Today snapshot and HTTPS for networking. Reassess this declaration before shipping an app or SDK change that bundles its own encryption implementation.

`just set-build` prints the next build number based on the [latest App Store Connect build](https://developer.apple.com/documentation/appstoreconnectapi/get-v1-builds), starting at 1. `just archive` injects it as `CURRENT_PROJECT_VERSION`, verifies the archived build number and saves the archive and IPA under `build/TestFlight/<timestamp>/` without uploading.

### OpenObserve configuration

Set `TUIST_OPENOBSERVE_CLIENT_TOKEN` to the OpenObserve RUM client token in the Git-ignored `.env.local` file. Run `mise exec -- just generate` to include it in the app's `Info.plist` as `OpenObserveClientToken`. Builds without a token can run with telemetry disabled.

### Verify Apple Health on a device

Use a provisioning profile for the BeatSense App ID with HealthKit enabled. On a fresh installation, verify that onboarding has no skip action and that the system sheet appears only after tapping **Continue**. Check that the sheet offers read access to the six history measurements, Sleep, Date of Birth, Biological Sex and Physical Effort together. Cancel or leave all types off. Confirm that no tab or cached reading appears, including after relaunch. With all types off, verify that **Open Settings** opens Settings and that returning without changes keeps onboarding visible without another sheet.

Verify that sharing only the profile and Physical Effort leaves onboarding visible. Confirm that a readable history sample opens the tabs with all three optional types off. Try an unset or inaccessible birthday, the first birthday, ages 17, 18 and 65, then revoke birthday access. Verify the range, adult fallback, source link and VoiceOver announcement for a short main sleep. Check that an upgrade with readable history still opens the tabs and that sleep details can request an outstanding date of birth.

Open Longevity before older history finishes importing. Verify that requests handled during onboarding do not appear again. On an upgrade with outstanding requests, verify that each optional sheet appears only after tapping its button and that declining one leaves the other sections usable. Check a missing profile, ages 19, 20, 89 and 90, two and three dates with VO₂ Max, and the FRIEND link. Limit or revoke access in Health and return. Confirm that previously visible estimates and averages clear or update, including records older than 90 days.

Compare the periods with Health across missing nights, a three-month boundary and a time zone change. Check that adding or deleting records around each threshold updates the period labels, averages and symbols together. Confirm that sparse metrics can show a shorter period or a summary while others retain three months. Check that overlapping Physical Effort samples and a midnight crossing count once. Verify VoiceOver reads the periods, values and day counts at large text sizes.

Reopen Longevity after backgrounding and after a cold launch. Verify that each cached section appears without a spinner. Backdate a resting heart rate reading, delete a VO₂ Max reading and edit the middle night of three consecutive nights. Verify both neighboring sleep shifts update. Revoke access to one type at a time and confirm its previous readings stay hidden. With only profile access revoked, the VO₂ Max trend should remain visible without an age estimate.

Test full access with an empty store, limited access, and one readable type. Change access in Health and return to the app. Confirm that revoking everything closes the tabs and that restoring one readable type opens them again. On an older installation with five measurements and Sleep already requested, check that **Continue** offers the outstanding VO₂ Max request. Leaving VO₂ Max off should keep other visible measurements available.

After a complete refresh, quit and reopen on the same day. Check for `snapshotResult=hit` and verify that `TodayLoad end` includes `snapshotWindowMs` and that the first activation does not cancel the load. Verify that Today shows the cached sleep heart rate and baseline comparison during the refresh. Check that unchanged cards stay in place, changed values replace the preview, and details wait for the new read. Repeat across midnight and after a time zone change. Check removal of the preview when the window loses access.

Leave an open metric detail on screen across local midnight, then repeat with the window suspended overnight. Check that the chart keeps its selected period, drops the previous day’s points and waits for verification. Confirm that Trends and Longevity show the new date ranges. Repeat with two iPad windows, changing the time zone while one is inactive. Each window should catch up when active, even without a new HealthKit sample.

Check the latest value and timestamp from the past seven days for heart rate, resting heart rate, HRV and blood oxygen. For respiratory rate, compare the mean of today’s measurements in Health with Today, the detail summary and today’s trend point. Check that a day with only yesterday’s readings leaves the Today card empty. After revoking access to one type in Health, return to Today and verify its empty state and that the other measurements still appear. Restore access and verify that the corresponding readings reappear.

Let a supported sample sync from a paired Apple Watch or another Health data source. Verify automatic updates while another tab is open. During a sync, send several changes for one type within 500 ms and check for a single follow-up pass for that type. With two active windows, verify that overlapping requests for the same type and day share a sync. Delete a source sample and verify that Today shows the latest remaining reading or the empty state. Include a condensed heart-rate series crossing the chart boundary and verify that only individual values inside the interval appear. Verify lock and unlock recovery on a physical device.

With a recorded night ending today, tap the sleep card. Confirm that opening the chart adds no `SleepSync` log. Compare its stage durations and the chart’s intervals with Health, including intervals before midnight. While the chart is open, correct a stage in Health and return to verify the chart updates. Check the stage names and interval times with VoiceOver. On a night with only a total sleep record, verify that Today shows the duration and identifies the missing stage detail. Check that 30 minutes of unclassified sleep is included in the total and that a longer duration also appears in its own row. Verify that overlapping stages count once, awake intervals are excluded, and deleting the night or withdrawing Sleep access clears both the chart and the card.

Interrupt a large measurement import between pages and a recent sleep sync before commit. Verify that saved pages survive and the uncommitted sleep batch runs again. With more than 90 days of visible history, verify that older records survive a relaunch and that replaying or deleting an older record leaves the current chart and baseline intact. Check limited access separately for each type, then expand access and check for earlier records. Check that relaunch resumes the unfinished metric and uses existing anchors for completed types. Verify that the oldest of the 90 wake dates includes the preceding night. Reopen the next day and check for an incremental sync even with sparse sleep history. Correct and delete a previous night. Verify that only the affected dates are reconciled and that a sleep notification does not refresh unrelated measurements.

Upgrade a V6 installation with existing sleep summaries and heart rate readings. Verify that history and anchors survive migration, today’s stages appear after sync and yesterday’s stages are unavailable. After two activations, check that measurements have no duplicate entries and that resting heart rate and HRV each have at most one baseline.

With a VO₂ Max reading older than 30 days, check its date, unit, value and launch preview. Verify the point in the 90-day detail chart and an empty 30-day chart when no newer data exists. Check that five earlier matching dates enable the comparison. Delete a qualifying day and confirm the baseline disappears without hiding the latest estimate.

Open each intraday chart on Today. Compare the chart with the measurements recorded since local midnight, including single readings and days with no samples. With the detail open, delete an earlier reading from Health and return to BeatSense. The chart should reflect the deletion even when the latest reading on the card stays the same.

Compare Today’s time asleep with the point for the same wake date in both Trends ranges. Check a night spanning midnight with an awakening and a separate nap. Correct or delete a past night and verify that its point changes or disappears. With no sleep today, check that earlier nights remain visible.

Compare sleep heart rate in Today, its detail chart and Trends with the median of heart rate readings from the main sleep. Include an evening before midnight, an awake gap and another sleep session. Change or delete a sleep interval, then a heart rate sample. Check that each change updates all three views and that resting heart rate remains independent. Check a night with heart rate data but no resting estimate. Verify that removing sleep access clears sleep heart rate without hiding ordinary heart rate.

With comparable HRV during at least 21 of the previous 28 main sleeps, verify that the sleep median agrees with the Trends point on the wake date. Include readings before midnight, during an awakening and after getting up. A daytime reading should change only the latest reading and timestamp. Correct or delete a sleep interval without editing HRV and verify both screens update. Revoke sleep access and verify the latest visible HRV remains available without a sleep comparison. Restore access and check that the sleep HRV history returns.

After the first import, close the app, add a reading several days in the past and delete another one in Health. Relaunch, wait for Today to finish and then open Trends. Verify the changed days, relaunch again and check that no points are duplicated. Repeat with limited access, revoked access and restored access. Check the day boundaries after changing time zones.

In Trends, verify that the default 30-day view covers today and the preceding 29 local dates. Select 7 Days and verify that all charts switch to today and the preceding six local dates. Select a date with multiple measurements and verify each daily value. Check that removing a sample or revoking read access updates the affected charts.

In the 30-day view, use sleep records with wake dates 9, 8 and 5 days ago. Check that a solid line connects the first two points, a dashed line connects the last two and neither line extends beyond the recorded dates. Tap the date 7 days ago and verify that it has no reading. Only the three recorded nights should contribute to the average, day count and VoiceOver readings. Switch to 7 Days and verify that only the last point remains and the gap legend disappears. Check that sleep heart rate and HRV remain dots only.

For all four baseline metrics, verify matching medians and bands across chart ranges. For resting heart rate, sleep heart rate and HRV, start with four consecutive comparable days ending yesterday and no earlier history. Check that both screens show the rules. Add earlier comparable days and verify the 7-day label at five days, the 14-day label at ten days and the regular baseline at 21 days. Remove those days and verify the transitions in reverse.

For a simulator smoke test, run the shared `BeatSense` scheme in Xcode so the app contains the simulated HealthKit entitlement.
