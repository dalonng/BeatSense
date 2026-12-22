import ProjectDescription

public enum AppTarget {
  private static let healthShareUsageDescription =
    "BeatSense reads your heart rate, resting heart rate, blood oxygen, respiratory rate, heart rate variability, "
      + "and VO₂ max from Apple Health to show recent measurements and personal baselines. BeatSense also reads sleep "
      + "data to show your sleep duration, sleep period, and recorded stages in Today. BeatSense saves your "
      + "measurement history, personal baselines, and sleep summaries on this device. If you share your date of birth, "
      + "BeatSense uses it only to show the recommended sleep duration for your age."

  public static func make() -> Target {
    .target(
      name: AppSettings.projectName,
      destinations: [.iPhone, .iPad],
      product: .app,
      bundleId: AppSettings.bundleId,
      deploymentTargets: .iOS(AppSettings.deploymentTarget),
      infoPlist: .extendingDefault(with: [
        "CFBundleLocalizations": .array(AppSettings.localizations.map { .string($0) }),
        "NSHealthShareUsageDescription": .string(healthShareUsageDescription),
        "OpenObserveClientToken": .string(Environment.openobserveClientToken.getString(default: "")),
        "UILaunchScreen": .dictionary([
          "UIColorName": .string("LaunchBackground"),
          "UIImageName": .string("LaunchMark"),
          "UIImageRespectsSafeAreaInsets": .boolean(false),
        ]),
      ]),
      sources: ["BeatSense/Sources/**"],
      resources: ["BeatSense/Resources/**"],
      entitlements: .dictionary([
        "com.apple.developer.healthkit": true,
      ]),
      scripts: [
        .pre(
          script: """
          set -eu
          cd "$SRCROOT"
          export PATH="$PATH:/opt/homebrew/bin:/usr/local/bin:$HOME/.local/bin"
          mise --no-env exec -- swiftformat --lint --script-input --config .swiftformat --cache ignore
          mise --no-env exec -- swiftlint lint --use-script-input-files --config .swiftlint.yml --no-cache
          touch "$SCRIPT_OUTPUT_FILE_0"
          """,
          name: "Check Swift Formatting and Lint",
          inputPaths: ["BeatSense/**/*.swift", "Project.swift", "Tuist.swift", "Tuist/**/*.swift"],
          // SwiftFormat treats every SCRIPT_INPUT_FILE as source, so track configuration separately.
          inputFileListPaths: ["Tuist/SwiftCheckConfigs.xcfilelist"],
          outputPaths: ["$(DERIVED_FILE_DIR)/SwiftChecks.stamp"],
          basedOnDependencyAnalysis: true
        ),
      ],
      dependencies: AppPackages.targetDependencies,
      settings: AppBuildSettings.settings
    )
  }
}
