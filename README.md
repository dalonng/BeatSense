# BeatSense
Turn Apple Health heart rate, HRV, and sleep data into digestible recovery and cardiovascular insights. Built with SwiftUI &amp; HealthKit.

## iOS development

Use Xcode 27 and mise for local development. The app targets iOS 27 or later. Today shows resting heart rate and heart rate variability (SDNN) together, with separate readings, timestamps, and personal baseline comparisons. Blood oxygen and respiratory rate show the latest visible readings from the past seven days. The heart rate card summarizes the same interval with the latest value, mean, maximum, minimum, and the share of measurements in each BPM range. Tap any of these five metrics to chart its readings for the current local calendar day. Resting heart rate and HRV open separately from their shared card. The time picker defaults to D (the full day). `1H` and `12H` show a window ending at the end of the latest reading’s hour today, or the current hour if there are no readings today. Early in the day the window starts at midnight and extends forward to its selected length. The chart reads the selected interval from SwiftData after a successful refresh has checked the measurements against HealthKit. Windows with more than 193 measurements display the low and high readings from each of 96 time intervals and the latest reading. An empty window keeps its time axis. Longevity and Health Insights are placeholders. `mise.toml` pins Just, Tuist, SwiftLint, and SwiftFormat.

On launch, BeatSense checks how many distinct wake dates have sleep summaries saved on this device. With at least 30, it skips the history import. The dates can be nonconsecutive. With fewer than 30, it imports visible sleep for the last 30 local wake dates, including today, once the system has handled the sleep permission request. On first use, tap **Connect Apple Health** in Today. The query includes the night before the earliest wake date and removes summaries for wake dates in the window that no longer have visible sleep. A failed import leaves the previous batch intact.

Today shows the main sleep session ending on the current local day. Its two badges show time asleep and the first and last recorded sleep times. Each refresh reads the currently visible sleep and wake intervals, skips in-bed records, and saves today's summary before displaying it. An empty result clears the card, and a read or save failure shows the sleep error state. Gaps of up to 90 minutes can belong to the same session. If several sessions end on the same date, the one with the most time asleep is selected, with the later session winning a tie.

Tap the sleep card to see the main sleep ending today, including any part before midnight. The chart shows the wake date, time asleep, sleep period and duration of each recorded stage. It connects consecutive stages and leaves gaps where there are no samples. The chart includes all unclassified intervals, even short ones. The card and chart share one in-memory session. Only the summary is saved.

The sleep card lists awake time first, followed by unclassified sleep, REM, core, and deep sleep. The unclassified row appears only when its duration exceeds 30 minutes. Its full duration always counts toward total sleep. Overlapping records count once. An explicit awake interval takes precedence and is excluded from total sleep. A specific sleep stage takes precedence over a generic asleep record. Time with only generic sleep records or with conflicting specific stages contributes to unclassified sleep. Gaps without samples contribute to neither sleep nor awake time.

Trends charts the five quantitative measurements over the last 7 or 30 local calendar days, including today. The range picker defaults to 30 days. Each day shows the mean heart rate, the latest resting heart rate, blood oxygen and respiratory rate, and the median HRV from readings comparable to that day's latest usable sample. Each HRV point can therefore represent a different two-hour time block. Days without visible readings appear as gaps. Both ranges use the same daily values read from SwiftData. Switching ranges filters the loaded snapshot immediately.

Each personal baseline uses the median of daily values from the previous 28 complete local days. The 10th and 90th percentiles give the usual range, with at least 21 valid days required. Resting heart rate uses the latest estimate each day from the same source and device when available.

For HRV, BeatSense selects the two-hour local time block with readings on the most distinct historical days. Eligible readings match the newest usable sample's source and device, with recording durations within 15 seconds of its duration. A zero duration matches only another zero duration. Ties go to the earlier time block. The baseline gives each day's median equal weight. Today displays the latest HRV reading and its timestamp separately from today's reference-block median. Only that median is compared with the baseline. If today has no comparable reading, the baseline remains available.

When Today's personal baseline is available, Trends overlays it on the resting heart rate and HRV charts. A shaded band marks the current P10–P90 usual range, and a dashed line marks the current median. On the HRV chart, the band and line describe the selected reference block. Both chart ranges use the same baseline.

On launch and foreground activation, the app synchronizes the five measurements independently of the selected tab. The first import covers today and the preceding 29 local calendar days through the refresh time. Later syncs use a separate HealthKit anchor per metric to import additions, late entries and deletions. Manual refresh and foreground notifications use the same path. HealthKit is read-only. Only an explicit connection action can request authorization.

For each metric, a single SwiftData transaction commits raw measurements, daily chart values, the current personal baseline when available, and the next anchor. A failed sync leaves the previous transaction intact and shows an error for that metric. The next sync resumes from the last committed anchor. The daily chart projection covers 30 local dates. Older raw readings outside the refreshed interval stay on the device.

Before resuming an anchor, the app checks the current read boundary and looks for one visible sample in the window. An empty change set keeps the saved days. A successful query with no visible history clears the metric in that window, its daily values, baseline and anchor. This can happen for several reasons, including a lack of samples. If the read boundary or display window requires earlier data, or an anchor becomes unusable, the metric is imported again. Midnight and time zone changes regroup the local days.

Today updates each card independently from saved measurements. Once all five syncs settle, Trends reads the successfully saved series and baselines from SwiftData. Switching tabs preserves loaded charts. Returning from the background revalidates the readings before displaying them again.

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
- `AACUseCases` reads, synchronizes and persists health data exclusively through `AAJServices` repositories. This rule allows direct authorization checks and change notifications that carry no samples. `RefreshHealthHistory` drives foreground sync and computes the values to persist. `RefreshHealthTrends` reads only the saved daily series and baselines. `LoadSleepHistory` checks local sleep coverage before checking authorization status. `ReadTodaySleep` checks the sleep scope before loading today’s session.
- `AAGComponents` owns business view components that have no view model dependency, including Today's metric views and heart rate charts. Component-specific translations are bundled with this package.
- `AAJServices.HealthAuthorizationRepository` checks request status and submits explicit read requests. It maps `HealthReadScope` to the system client’s scope and translates authorization errors. Only visible samples establish what the app can read.
- `AAJServices.HealthMeasurementRepository` serializes refreshes for each metric across windows. It loads each cursor before querying HealthKit, then commits measurements, derived data and the new cursor before enabling local chart reads.
- `AAJServices.SleepSummaryRepository.today()` returns the main sleep ending today as a `SleepSession?` after saving its summary. `last30Days()` reads and saves today and the preceding 29 local wake dates, returning visible summaries oldest first. The repository serializes writes across windows. `LoadSleepHistory` coordinates the automatic import so that each local day and time zone needs only one successful backfill per launch.
- `AAKHealthKit` provides its read-only client through `DependencyValues.appleHealthClient`. Authorization, observation, and sample queries across windows, repositories, and launch tasks use the same live HealthKit store. The client computes the main sleep session from visible samples and expands quantity series into individual measurements. See the [Apple Health service boundary](docs/adr/0001-apple-health-service-boundary.md).
- `AAKHealthKit.HealthKitTypes.heartRateTypes` groups heart rate, resting heart rate, walking heart rate average, HRV (SDNN), and one-minute heart rate recovery. The full catalog also includes blood oxygen, respiratory rate, and sleep analysis. Today and Trends request the types their queries use.
- `AALObservability` reads the OpenObserve client token and RUM application ID from the app bundle. With a configured token and tracking consent, app launch enables Logs for the `default` organization using `openobserve-production-f2389cc3.up.railway.app` over HTTPS. `Observability.logger` exposes a SwiftLog logger for OpenObserve. Explicitly call `Observability.start()` on the main actor to enable RUM and make `Observability.metrics` and `Observability.events` available. Keep health data and personal identifiers out of telemetry messages, metadata, errors, and event names.
- `AAMStorages` exposes a dedicated store for each domain. The stores share one protected on-device SwiftData database, excluded from backup. Each domain owns its queries, validation and reconciliation. The internal `HealthDataStore` opens the database lazily and `HealthDatabase` serializes reads and transactions.
- `SleepSummaryStore.shared` saves sleep summaries. Call `try await store.save(summary, timeZone: zone)` with the time zone at waking. The end date determines the local wake day. Saving again for that day replaces the full summary. Read it with `try await store.summary(forWakeDayContaining: date, timeZone: zone)`. Both calls default to the current time zone and proceed even when the calling task is cancelled.
- `HealthMeasurementStore.shared` saves heart rate and resting heart rate in BPM, HRV in milliseconds (SDNN), blood oxygen as a fraction, and respiratory rate in breaths per minute. Use `apply(_:for:in:timeZone:project:)` for full imports and deltas. Read `measurements(for:in:)` for raw samples and `trend(for:)` for daily values and the baseline together. The window includes the start and excludes the end, using measurement end times. Schema V4 adds daily values and cursors, preserving V1 sleep summaries, V2 measurements and V3 baselines.
- `AANModels` defines the shared health value types. Under `Sources/Health/`, heart rate and HRV models live in `HeartRate/`, blood oxygen and breathing rate in `Respiratory/`, and sleep stages and summaries in `Sleep/`. `History/` contains cross-metric readings and time series. `Baselines/` contains the personal range, history window and reference conditions.
- `AAODesignSystem` provides design tokens.
- `AAPConfigurations` provides app configuration.
- `AARFoundation` owns launch task scheduling, SwiftLog backends for Unified Logging and stdout, and signposts for events and timed operations. Import it to use `#url("https://example.com")` for a non-optional `URL`. The compiler checks that the string literal has an absolute URL and that HTTP and HTTPS URLs have a host.

The project excludes the legacy recording, playback, and translation services, ONNX binaries, SenseVoice transcription, Vocsy screens, and conversation persistence.

The packages require Swift tools 6.4. The application modules are local Swift packages. The root `.package.resolved` records the versions of `swift-log`, `swift-dependencies`, `swift-syntax`, `openobserve-sdk-ios`, and their transitive dependencies.

### App launch

`BeatSenseApp.init()` runs `AppBootstrapper()` to configure SwiftLog and registers one `LoadSleepHistory` with the app’s `LaunchManager`. Each window opens directly to the main tabs. The first active window starts the registered tasks. The manager checks each task’s eligibility and runs up to four concurrently.

Later window activations, calendar changes, connecting Apple Health and manually refreshing Today ask the manager to recheck the sleep task. It coalesces overlapping requests. A successful backfill runs at most once per local wake date and time zone during a launch, even when fewer than 30 nights are visible. Today independently reads the current day.

`AAAFeatures.AppDelegate` forwards UIKit launch options from `didFinishLaunchingWithOptions` to `AppBootstrapper` for integrations that require this callback.

### Logging

The bootstrapper skips SwiftLog configuration and OpenObserve startup when `XCODE_RUNNING_FOR_PREVIEWS=1` or `XCTestConfigurationFilePath` is set. Debug uses a `.debug` threshold with Unified Logging and console output. Release uses an `.info` threshold with Unified Logging. When OpenObserve Logs starts successfully, SwiftLog also sends eligible events to its remote handler under the same threshold. Unified Logging marks messages and metadata as private. Console output writes them to stdout in cleartext. The first bootstrap configuration applies for the process lifetime. SwiftLog producers can use `AppLogging.logger(category:)`, and the logger's signpost helpers use the same subsystem and category. Keep health data and personal identifiers out of all log and signpost payloads.

Console output uses UTC ISO 8601 timestamps with fractional seconds. For both backends, per-event metadata overrides logger metadata, which overrides values from the metadata provider.

Set `AppLogging.Configuration.metadataProvider` to supply dynamic metadata at bootstrap. Each backend evaluates the effective provider when it emits an event. A SwiftLog logger can supply its own provider to override the process default.

Both signpost interval helpers propagate the operation's concrete error type. The async helper runs the operation on the caller's actor and supports non-`Sendable` results.

`just format` and `just lint` cover app, `AAA/`, and Tuist files. The app's build-phase checks cover app and Tuist files.

The sandboxed `Check Swift Formatting and Lint` build phase runs SwiftFormat and SwiftLint in read-only mode before compiling the app. Formatting and lint violations fail the build. Run `mise exec -- just format` to apply formatting before building in Xcode.

Run `mise exec -- just test` to execute every local package with a test suite. It prefers a booted iOS 27 or later simulator. To choose a device, pass its UDID with `mise exec -- just test <simulator-udid>`. The `AARFoundation` suite covers `LaunchManager`. When testing `AAAFeatures` directly with `xcodebuild`, pass `STRING_CATALOG_GENERATE_SYMBOLS=YES` to generate its localized Swift symbols.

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

For each quantitative type with a sample dated within the past seven days, verify that Today shows the latest value and its timestamp. After revoking access to one type in Health, return to Today and verify its empty state and that the other measurements still appear. Restore access and verify that visible readings from the past seven days reappear.

Let a supported sample sync from a paired Apple Watch or another Health data source. Verify that Today updates without tapping Refresh, including after switching away from Today and back. Delete a source sample and verify that Today shows the latest remaining reading or the empty state. Include a condensed heart-rate series crossing the chart boundary and verify that only individual values inside the interval appear. Verify lock and unlock recovery on a physical device.

With a recorded night ending today, tap the sleep card. Compare its stage durations and the chart’s intervals with Health, including intervals before midnight. While the chart is open, correct a stage in Health and return to verify the chart updates. Check the stage names and interval times with VoiceOver. On a night with only a total sleep record, verify that Today shows the duration and identifies the missing stage detail. Check that 30 minutes of unclassified sleep is included in the total and that a longer duration also appears in its own row. Verify that overlapping stages count once, awake intervals are excluded, and deleting the night or withdrawing Sleep access clears both the chart and the card.

With fewer than 30 wake dates saved locally, verify that the import includes the night before the oldest of the 30 wake dates and reconciles deleted nights inside the window. After accumulating 30 distinct saved wake dates, relaunch and verify that the history import is skipped and Today still reads the current day.

Upgrade a device with existing sleep summaries and heart rate readings. Verify that previously saved records survive migration. After refreshing twice, check that measurements have no duplicate entries and that resting heart rate and HRV each have at most one baseline.

Open each quantitative metric on Today. Compare the chart with the measurements recorded since local midnight, including single readings and days with no samples. With the detail open, delete an earlier reading from Health and return to BeatSense. The chart should reflect the deletion even when the latest reading on the card stays the same.

With HRV readings in the same two-hour block on at least 21 of the previous 28 days, verify that a newer reading in another block updates the latest value and timestamp while the baseline stays available. Check today's reference-block median against today's comparable readings. On a day with only out-of-block readings, verify that Today still shows the latest reading and says there is no comparable reading today.

After the first import, close the app, add a reading several days in the past and delete another one in Health. Relaunch, wait for Today to finish and then open Trends. Verify the changed days, relaunch again and check that no points are duplicated. Repeat with limited access, revoked access and restored access. Check the day boundaries after changing time zones.

In Trends, verify that the default 30-day view covers today and the preceding 29 local dates. Select 7 Days and verify that all charts switch to today and the preceding six local dates. Select a date with multiple measurements and verify each daily value. Check that days without samples appear as gaps, and that removing a sample or revoking read access updates the affected charts. With at least 21 comparable days, check that the resting heart rate and HRV baseline bands and medians match for both ranges. With fewer than 21 comparable days, verify that the charts indicate the baseline is still building.

For a simulator smoke test, run the shared `BeatSense` scheme in Xcode so the app contains the simulated HealthKit entitlement.
