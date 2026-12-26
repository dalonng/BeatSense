import ProjectDescription

public enum AppTarget {
  private static let healthShareUsageDescription =
    "BeatSense reads heart rate, resting heart rate, blood oxygen, respiratory rate, heart rate variability and "
      + "VO₂ max from Apple Health to show recent readings and personal baselines. Today uses sleep data to show "
      + "duration, timing and stages. Measurement history, baselines and sleep summaries stay on this device. "
      + "Sharing your date of birth lets us tailor sleep recommendations to your age. Longevity reads 6 months of "
      + "data for trends. You can also share your date of birth and biological sex to estimate cardio fitness age "
      + "and Physical Effort to calculate Heart Points."

  /// App Store Connect requires this key even though HealthKitAuthorization requests no write types.
  private static let healthUpdateUsageDescription =
    "BeatSense reads Apple Health data to show your health trends. "
      + "It does not add, change, or delete records in Apple Health."

  /// Include tests, macros and packages that the current configuration does not link.
  private static let swiftCheckInputs: [FileListGlob] = [
    "BeatSense/**/*.swift",
    .glob("AAA/**/*.swift", excluding: ["AAA/*/.build/**", "AAA/*/.swiftpm/**"]),
    "Project.swift",
    "Tuist.swift",
    "Tuist/**/*.swift",
  ]

  public static func make() -> Target {
    .target(
      name: AppSettings.projectName,
      destinations: [.iPhone, .iPad],
      product: .app,
      bundleId: AppSettings.bundleId,
      deploymentTargets: .iOS(AppSettings.deploymentTarget),
      infoPlist: .extendingDefault(with: [
        "CFBundleDisplayName": .string(AppSettings.projectName),
        "CFBundleLocalizations": .array(AppSettings.localizations.map { .string($0) }),
        "CFBundleShortVersionString": .string("$(MARKETING_VERSION)"),
        "CFBundleVersion": .string("$(CURRENT_PROJECT_VERSION)"),
        "ITSAppUsesNonExemptEncryption": false,
        "NSHealthShareUsageDescription": .string(healthShareUsageDescription),
        "NSHealthUpdateUsageDescription": .string(healthUpdateUsageDescription),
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
          inputPaths: swiftCheckInputs,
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
