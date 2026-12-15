# BeatSense
Turn Apple Health heart rate, HRV, and sleep data into digestible recovery and cardiovascular insights. Built with SwiftUI &amp; HealthKit.

## iOS development

Use Xcode 27 and mise for local development. The app targets iOS 27 or later. Today shows resting heart rate and heart rate variability (SDNN) together, with separate readings, timestamps, and personal baseline comparisons. Blood oxygen shows the latest visible reading from the past seven days. The heart rate card summarizes the same interval with the latest value, mean, maximum, minimum, and the share of measurements in each BPM range. Tap any of these five metrics to chart its readings for the current local calendar day. Resting heart rate and HRV open separately from their shared card.

Today and respiratory rate details show the arithmetic mean of all valid readings ending from local midnight up to the refresh time. Each measurement contributes equally, including readings that the chart omits on dense days. The app rounds the mean to one decimal place for display. The detail page compares that displayed average with the [adult resting reference range](https://medlineplus.gov/ency/article/007198.htm) of 12 to 20 breaths per minute. This comparison does not establish whether the person was at rest. The timeline spans local midnight through the hour of the last reading. Starting with the latest reading, it keeps visible points at least 10 minutes apart. A full hour without readings breaks the line. Tap the chart to see the nearest visible point’s measured value, reference range comparison and local time. Tap the same point again to clear the selection. Neither spacing nor selection changes the daily mean. With no readings today, the card shows an empty state, the chart keeps the full-day axis and the page omits the comparison.

For the other four metrics, the time picker defaults to D (the full day). `1H` and `12H` show a window ending at the end of the latest reading’s hour today, or the current hour if there are no readings today. Early in the day the window starts at midnight and extends forward to its selected length. The chart reads the selected interval from SwiftData after a successful refresh has checked the measurements against HealthKit. Windows with more than 193 measurements display the low and high readings from each of 96 time intervals and the latest reading. An empty window keeps its time axis. Longevity and Health Insights are placeholders. `mise.toml` pins Just, Tuist, SwiftLint, and SwiftFormat.

On first use, tap **Connect Apple Health** in Today. Once the system has handled the request, BeatSense prioritizes visible measurements and sleep summaries for the last 90 local dates, including today. Each type has its own progress in SwiftData. Missing days are valid. The import can finish even with sparse readings. Sleep includes the night before the first wake date and saves its summaries and anchor in one transaction. An interruption leaves that batch for the next launch.

After each type finishes its recent sync, BeatSense fills in older history as far back as HealthKit makes it visible for that type. A single low-priority task alternates between types, saving each page and its own anchor together in SwiftData. An interruption or a failed page leaves the last committed page available for the next launch. The app can use more local storage and battery during the first import, particularly for several years of heart rate data. Older readings and sleep summaries stay on the device. No additional authorization or background delivery is required.

Today shows the main sleep session ending on the current local day. Its two badges show time asleep and the first and last recorded sleep times. Each refresh reads the currently visible sleep and wake intervals, skips in-bed records, and saves today's summary before displaying it. An empty result clears the card, and a read or save failure shows the sleep error state. Gaps of up to 90 minutes can belong to the same session. If several sessions end on the same date, the one with the most time asleep is selected, with the later session winning a tie.

Tap the sleep card to see the main sleep ending today, including any part before midnight. The chart shows the wake date, time asleep, sleep period and duration of each recorded stage. It connects consecutive stages and leaves gaps where there are no samples. The chart includes all unclassified intervals, even short ones. The card and chart share one in-memory session. Only the summary and sync metadata are persisted.

The sleep card lists awake time first, followed by unclassified sleep, REM, core, and deep sleep. The unclassified row appears only when its duration exceeds 30 minutes. Its full duration always counts toward total sleep. Overlapping records count once. An explicit awake interval takes precedence and is excluded from total sleep. A specific sleep stage takes precedence over a generic asleep record. Time with only generic sleep records or with conflicting specific stages contributes to unclassified sleep. Gaps without samples contribute to neither sleep nor awake time.

Trends charts the five quantitative measurements over the last 7 or 30 local calendar days, including today. The range picker defaults to 30 days. Each day shows mean heart rate and respiratory rate, the latest resting heart rate and blood oxygen readings, and the median HRV from readings comparable to that day's latest usable sample. Each HRV point can therefore represent a different two-hour time block. Days without visible readings appear as gaps. Both ranges use the same daily values read from SwiftData. Switching ranges filters the loaded snapshot immediately.

The amount of history saved on the device is independent of the baseline window and source filters. Each personal baseline uses the median of daily values from the previous 28 complete local days. The 10th and 90th percentiles give the usual range, with at least 21 valid days required. Resting heart rate uses the latest estimate each day from the same source and device when available.

For HRV, BeatSense selects the two-hour local time block with readings on the most distinct historical days. Eligible readings match the newest usable sample's source and device, with recording durations within 15 seconds of its duration. A zero duration matches only another zero duration. Ties go to the earlier time block. The baseline gives each day's median equal weight. Today displays the latest HRV reading and its timestamp separately from today's reference-block median. Only that median is compared with the baseline. If today has no comparable reading, the baseline remains available.

When Today's personal baseline is available, Trends overlays it on the resting heart rate and HRV charts. A shaded band marks the current P10–P90 usual range, and a dashed line marks the current median. On the HRV chart, the band and line describe the selected reference block. Both chart ranges use the same baseline.

BeatSense starts synchronization independently of the selected tab. While the app is active, `HKObserverQuery` notifications are coalesced by type. Only the changed types query HealthKit for additions, corrections and deletions. Relaunch, foreground activation and manual refresh also check each anchor to catch missed changes. HealthKit access is read-only. Only an explicit connection action can request authorization.

For the recent 90-day interval, each quantitative metric saves unfinished pages and their anchors in SwiftData. The next launch resumes from the last saved page. The final transaction publishes the measurements, 30-day chart values, current baseline when available and final anchor together, then clears the pages. A failed transaction leaves the previous results and progress intact. An old 30-day anchor that cannot cover the 90-day interval triggers a one-time rebuild. Older readings outside the refreshed interval stay on the device.

Before resuming a recent anchor, the app checks the current read boundary and looks for one visible sample in the window. An empty change set keeps the saved days. The first respiratory rate sync after each launch recalculates daily means from local samples so older daily values cannot appear as averages. A successful query with no visible history clears the metric in that window, its daily values, baseline and anchor. This can happen for several reasons, including a lack of samples. If the read boundary or display window requires earlier data, or an anchor becomes unusable, the metric is imported again. Midnight and time zone changes regroup the local days.

Each new window starts one read. Its first activation keeps that read, even if it started while the scene was inactive. Today reads a single encrypted binary property list from `UserDefaults` alongside the HealthKit authorization check. The preview includes the five measurement cards and a sleep summary, so it can appear before SwiftData opens. A preview from the same local day and time zone can appear before the check completes. It may briefly show a reading that has since been removed or made inaccessible. The live result replaces changed cards, clears empty or inaccessible readings, and shows errors for failed queries. An unchanged card stays in place. Sleep details wait for live stages. Measurement charts and Trends always wait for verification.

The first completed sync after upgrading seeds the preview. The system can back up preferences containing the ciphertext. The random AES-GCM key is stored separately in Caches with complete file protection and is excluded from backup. If the key is purged or the preview is missing or unreadable, the normal read rebuilds it. Clearing the preview removes both the preference and the key.

The V6 history store adds measurement checkpoints and a sleep cursor. It retains the table used by earlier builds to preserve migration compatibility. Opening the database removes any legacy preview row. Once all five syncs settle, Trends reads the successfully saved series and baselines from SwiftData. Switching tabs preserves loaded charts. Returning from the background revalidates the readings before displaying them again.

Run these commands from the repository root.

```sh
./Scripts/setup.sh        # Install the pinned tools and generate the workspace
mise exec -- just open    # Generate the workspace and open it in Xcode
mise exec -- just open-beta # Generate the workspace and open it in Xcode Beta
mise exec -- just build   # Format Swift files and build for iOS Simulator
mise exec -- just verify  # Check the generated project file
mise exec -- just test    # Run all package tests on an existing iOS simulator
mise exec -- just lint    # Check Swift code for lint violations
mise exec -- just format  # Format Swift files in place
mise exec -- just audit   # Review committed changes against origin/main
mise exec -- just audit-wip # Review staged and unstaged changes
```

With mise active in your shell, run recipes directly with `just`.

The audit recipes require the `codex` CLI on your `PATH` and run it in a read-only sandbox. Pass a branch to `just audit <branch>` to use its local `origin/<branch>` reference as the base. Both recipes use the [cognitive debt review criteria](docs/prompts/cognitive-debt.md).

`Project.swift` assembles the Tuist project from the app settings, target, build settings, and shared scheme in `Tuist/ProjectDescriptionHelpers/`.

Tuist generates the Xcode JSON project configuration at `BeatSense.xcodeproj/project.xcproj`.

### Local Swift packages

`AAA/` contains BeatSense's local Swift packages. `AppPackages.swift` registers their products with the app. Each package maintains its own source, resource, dependency, and test declarations.

The package name prefixes define the architecture order below.

- `AAAFeatures` owns all top-level feature UI, including root navigation, feature screens, screen-level view models, and localized interface copy.
- `AACUseCases` reads, synchronizes and persists health data exclusively through `AAJServices` repositories. This rule allows direct authorization checks and change notifications that carry no samples. `RefreshHealthHistory` drives foreground sync and computes the values to persist. `RefreshHealthTrends` reads only the saved daily series and baselines. `LoadSleepHistory` checks the sleep authorization request status before syncing history. `ReadTodaySleep` checks the sleep scope before loading today’s session.
- `AAGComponents` owns business view components that have no view model dependency, including Today's metric views and heart rate charts. Component-specific translations are bundled with this package.
- `AAJServices.HealthAuthorizationRepository` checks request status and submits explicit read requests. It maps `HealthReadScope` to the system client’s scope and translates authorization errors. Only visible samples establish what the app can read.
- `AAJServices.HealthMeasurementRepository` serializes refreshes for each metric across windows. It loads each cursor before querying HealthKit, then commits measurements, derived data and the new cursor before enabling local chart reads.
- `AAJServices.SleepSummaryRepository.today()` returns the main sleep ending today as a `SleepSession?` after saving its summary. `synchronizeHistory()` imports the most recent 90 wake dates first. Separate recent and older anchors track progress. Each has a local sample UUID to date index to locate deletions. Corrections recheck the affected days and adjacent nights. The database serializes commits. Older pages never replace wake days in the recent interval.
- `AAKHealthKit` provides its read-only client through `DependencyValues.appleHealthClient`. Authorization, observation, and sample queries across windows, repositories, and launch tasks use the same live HealthKit store. The client computes the main sleep session from visible samples and expands quantity series into individual measurements. See the [Apple Health service boundary](docs/adr/0001-apple-health-service-boundary.md).
- `AAKHealthKit.HealthKitTypes.heartRateTypes` groups heart rate, resting heart rate, walking heart rate average, HRV (SDNN), and one-minute heart rate recovery. The full catalog also includes blood oxygen, respiratory rate, and sleep analysis. Today and Trends request the types their queries use.
- `AALObservability` reads the OpenObserve client token and RUM application ID from the app bundle. With a configured token and tracking consent, app launch enables Logs for the `default` organization using `openobserve-production-f2389cc3.up.railway.app` over HTTPS. `Observability.logger` exposes a SwiftLog logger for OpenObserve. Explicitly call `Observability.start()` on the main actor to enable RUM and make `Observability.metrics` and `Observability.events` available. Keep health data and personal identifiers out of telemetry messages, metadata, errors, and event names.
- `AAMStorages` exposes a dedicated store for each domain. The history stores share one protected on-device SwiftData database, excluded from backup. `TodaySnapshotStore` manages the disposable preview separately. Each domain owns its queries, validation and reconciliation. The internal `HealthDataStore` opens the database lazily and `HealthDatabase` serializes reads and transactions.
- `SleepSummaryStore.shared` saves sleep summaries. Call `try await store.save(summary, timeZone: zone)` with the time zone at waking. The end date determines the local wake day. Saving again for that day replaces the full summary. Read it with `try await store.summary(forWakeDayContaining: date, timeZone: zone)`. Both calls default to the current time zone and proceed even when the calling task is cancelled.
- `HealthMeasurementStore.shared` saves heart rate and resting heart rate in BPM, HRV in milliseconds (SDNN), blood oxygen as a fraction, and respiratory rate in breaths per minute. Use `apply(_:for:in:timeZone:projectingFrom:allowProjectionReuse:project:)` for full imports and deltas. Read `measurements(for:in:)` for raw samples and `trend(for:)` for daily values and the baseline together. The window includes the start and excludes the end, using measurement end times. Schema V4 adds daily values and cursors, preserving V1 sleep summaries, V2 measurements and V3 baselines.
- `AANModels` defines the shared health value types. Under `Sources/Health/`, heart rate and HRV models live in `HeartRate/`, blood oxygen in `Respiratory/`, and sleep stages and summaries in `Sleep/`. `History/` contains cross-metric readings and time series. `Baselines/` contains the personal range, history window and reference conditions.
- `AAODesignSystem` provides design tokens.
- `AAPConfigurations` provides app configuration.
- `AARFoundation` owns launch task scheduling, SwiftLog backends for Unified Logging and stdout, and signposts for events and timed operations. Import it to use `#url("https://example.com")` for a non-optional `URL`. The compiler checks that the string literal has an absolute URL and that HTTP and HTTPS URLs have a host.

The project excludes the legacy recording, playback, and translation services, ONNX binaries, SenseVoice transcription, Vocsy screens, and conversation persistence.

The packages require Swift tools 6.4. The application modules are local Swift packages. The root `.package.resolved` records the versions of `swift-log`, `swift-dependencies`, `swift-syntax`, `openobserve-sdk-ios`, and their transitive dependencies.

### App launch

iOS displays the centered BeatSense mark on a light or dark background using `UILaunchScreen`. Each window keeps the same artwork over the mounted tabs until Today receives a preview, starts displaying live cards, or shows a connection or error state. There is no minimum display time. After one second the overlay gives way to the normal loading UI even if preparation is still pending. Foreground refreshes do not replay the launch screen.

`BeatSenseApp.init()` runs `AppBootstrapper()` to configure SwiftLog and registers one `LoadSleepHistory` with the app’s `LaunchManager`. Each window opens directly to the main tabs. The first active window starts the registered tasks. The manager checks each task’s eligibility and runs up to four concurrently.

Window activations, calendar changes, connecting Apple Health, manual refresh and sleep notifications ask the manager to recheck the sleep task. It coalesces overlapping requests. The persisted sleep anchor determines whether the task needs a backfill or a delta. Today independently reads the current session for its stage chart.

`AAAFeatures.AppDelegate` forwards UIKit launch options from `didFinishLaunchingWithOptions` to `AppBootstrapper` for integrations that require this callback.

### Logging

The bootstrapper skips SwiftLog configuration and OpenObserve startup when `XCODE_RUNNING_FOR_PREVIEWS=1` or `XCTestConfigurationFilePath` is set. Debug uses a `.debug` threshold with Unified Logging and console output. Release uses an `.info` threshold with Unified Logging. When OpenObserve Logs starts successfully, SwiftLog also sends eligible events to its remote handler under the same threshold. Unified Logging marks messages and metadata as private. Console output writes them to stdout in cleartext. The first bootstrap configuration applies for the process lifetime. SwiftLog producers can use `AppLogging.logger(category:)`, and the logger's signpost helpers use the same subsystem and category. Keep health data and personal identifiers out of all log and signpost payloads.

Console output uses UTC ISO 8601 timestamps with fractional seconds. For both backends, per-event metadata overrides logger metadata, which overrides values from the metadata provider.

Set `AppLogging.Configuration.metadataProvider` to supply dynamic metadata at bootstrap. Each backend evaluates the effective provider when it emits an event. A SwiftLog logger can supply its own provider to override the process default.

Both signpost interval helpers propagate the operation's concrete error type. The async helper runs the operation on the caller's actor and supports non-`Sendable` results.

`just format` and `just lint` cover app, `AAA/`, and Tuist files. The app's build-phase checks cover app and Tuist files.

The sandboxed `Check Swift Formatting and Lint` build phase runs SwiftFormat and SwiftLint in read-only mode before compiling the app. Formatting and lint violations fail the build. Run `mise exec -- just format` to apply formatting before building in Xcode.

Run `mise exec -- just test` to execute every local package with a test suite. It prefers a booted iOS 27 or later simulator. To choose a device, pass its UDID with `mise exec -- just test <simulator-udid>`. The `AARFoundation` suite covers `LaunchManager`. When testing `AAAFeatures` or `AAGComponents` directly with `xcodebuild`, pass `STRING_CATALOG_GENERATE_SYMBOLS=YES` to generate localized Swift symbols.

### Timing Today on launch

Filter for `TodayLoad` in Xcode or OpenObserve Logs. The `TodayPerformance` SwiftLog logger emits timings at `info` in both Debug and Release. When OpenObserve Logs is active, the app forwards these events through its standard log handler. The messages contain no sample values or sample timestamps. Match begin, metric and end lines by the per-attempt `id`. Expect one `initial` read on cold launch. Later activations and calendar changes trigger `revalidation`. A superseded or cancelled attempt can overlap the next one.

For the initial read, look for `snapshotStore=userDefaultsBinaryPlist`. The `snapshotResult` field distinguishes a hit from a miss. `snapshotReadMs` measures the repository call off the main actor, including key lookup, authenticated decryption, decoding and validation on a hit. Compare cold launches on the same device and build configuration after the first completed sync. Use only hits when comparing preview latency.

On the `TodayLoad end` line, `snapshotMs` reports time from the start of the read to delivery of a cached preview. `snapshotWindowMs` measures the same event from window coordinator creation. Both fields are absent on a cache miss. `totalMs` measures the foreground refresh including snapshot maintenance. `windowMs` starts when the window's coordinator is created and includes any earlier attempts. Neither measures frame rendering. `readyMs` marks the start of live card queries after preparation. `firstResultMs`, `sleepMs` and each metric's time are offsets from the start of this read, including empty and error results. `spreadMs` measures the gap between the first and last card updates.

Each metric line separates repository synchronization (including HealthKit, trend calculation and persistence) in `syncMs`, SwiftData retrieval in `readMs` and Today summary calculation in `projectMs`. The metrics run concurrently, so their durations overlap.

### Local signing

Set your Apple Developer Team ID in the Git-ignored `.env.local` file at the repository root.

```dotenv
TUIST_DEVELOPMENT_TEAM=YOUR_TEAM_ID
```

Run `mise exec -- just generate` after changing the Team ID. Simulator builds can run without `.env.local`.

### OpenObserve configuration

Set `TUIST_OPENOBSERVE_CLIENT_TOKEN` to the OpenObserve RUM client token in the Git-ignored `.env.local` file. Run `mise exec -- just generate` to include it in the app's `Info.plist` as `OpenObserveClientToken`. Builds without a token can run with telemetry disabled.

### Verify Apple Health on a device

Use a provisioning profile for the BeatSense App ID with HealthKit enabled. On a fresh installation, open Today and tap **Connect Apple Health**. Verify that the system sheet offers read access to the five quantitative measurements and Sleep together.

On an installation already connected to the five measurements, verify that Today and Trends continue showing the existing readings after the upgrade. Open the sleep card’s connection action and verify that the sheet requests only Sleep. Leaving Sleep off should keep all five measurements and their history available.

After a complete refresh, quit and reopen on the same day. Check for `snapshotResult=hit` and verify that `TodayLoad end` includes `snapshotWindowMs` and that the first activation does not cancel the load. Verify that unchanged cards stay in place, changed values replace the preview, and details wait for the new read. Repeat across midnight and after a time zone change. Check removal of an old preview after revoking access and completing a refresh.

Check the latest value and timestamp from the past seven days for heart rate, resting heart rate, HRV and blood oxygen. For respiratory rate, compare the mean of today’s measurements in Health with Today, the detail summary and today’s trend point. Check that a day with only yesterday’s readings leaves the Today card empty. After revoking access to one type in Health, return to Today and verify its empty state and that the other measurements still appear. Restore access and verify that the corresponding readings reappear.

Let a supported sample sync from a paired Apple Watch or another Health data source. Verify that Today updates without tapping Refresh, including after switching away from Today and back. Delete a source sample and verify that Today shows the latest remaining reading or the empty state. Include a condensed heart-rate series crossing the chart boundary and verify that only individual values inside the interval appear. Verify lock and unlock recovery on a physical device.

With a recorded night ending today, tap the sleep card. Compare its stage durations and the chart’s intervals with Health, including intervals before midnight. While the chart is open, correct a stage in Health and return to verify the chart updates. Check the stage names and interval times with VoiceOver. On a night with only a total sleep record, verify that Today shows the duration and identifies the missing stage detail. Check that 30 minutes of unclassified sleep is included in the total and that a longer duration also appears in its own row. Verify that overlapping stages count once, awake intervals are excluded, and deleting the night or withdrawing Sleep access clears both the chart and the card.

Interrupt a large first import between pages in both the recent and older intervals. With more than 90 days of visible history, verify that older records survive a relaunch and that replaying or deleting an older record leaves the current chart and baseline intact. Check limited access separately for each type, then expand access and check for earlier records. Check that relaunch resumes the unfinished metric and uses existing anchors for completed types. Verify that the oldest of the 90 wake dates includes the preceding night and that sparse sleep history does not trigger another full import. Correct and delete a previous night. Verify that only the affected dates are reconciled and that a sleep notification does not refresh unrelated measurements.

Upgrade a device with existing sleep summaries and heart rate readings. Verify that previously saved records survive migration. After refreshing twice, check that measurements have no duplicate entries and that resting heart rate and HRV each have at most one baseline.

Open each quantitative metric on Today. Compare the chart with the measurements recorded since local midnight, including single readings and days with no samples. With the detail open, delete an earlier reading from Health and return to BeatSense. The chart should reflect the deletion even when the latest reading on the card stays the same.

With HRV readings in the same two-hour block on at least 21 of the previous 28 days, verify that a newer reading in another block updates the latest value and timestamp while the baseline stays available. Check today's reference-block median against today's comparable readings. On a day with only out-of-block readings, verify that Today still shows the latest reading and says there is no comparable reading today.

After the first import, close the app, add a reading several days in the past and delete another one in Health. Relaunch, wait for Today to finish and then open Trends. Verify the changed days, relaunch again and check that no points are duplicated. Repeat with limited access, revoked access and restored access. Check the day boundaries after changing time zones.

In Trends, verify that the default 30-day view covers today and the preceding 29 local dates. Select 7 Days and verify that all charts switch to today and the preceding six local dates. Select a date with multiple measurements and verify each daily value. Check that days without samples appear as gaps, and that removing a sample or revoking read access updates the affected charts. With at least 21 comparable days, check that the resting heart rate and HRV baseline bands and medians match for both ranges. With fewer than 21 comparable days, verify that the charts indicate the baseline is still building.

For a simulator smoke test, run the shared `BeatSense` scheme in Xcode so the app contains the simulated HealthKit entitlement.
