import ProjectDescription

public enum AppTarget {
  private static let healthShareUsageDescription =
    "BeatSense reads your heart rate, resting heart rate, blood oxygen, respiratory rate, and heart rate variability "
      + "from Apple Health to show recent measurements and personal baselines. BeatSense also reads sleep data to show "
      + "your sleep duration, sleep period, and recorded stages in Today. BeatSense saves your measurement history, "
      + "personal baselines, and sleep summaries on this device."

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
          path: "Scripts/format-and-lint.sh",
          name: "Check Swift Formatting and Lint",
          inputPaths: [
            "Scripts/format-and-lint.sh",
            ".swiftformat",
            ".swiftlint.yml",
            "mise.toml",
            "BeatSense/**/*.swift",
            "Project.swift",
            "Tuist.swift",
            "Tuist/**/*.swift",
          ],
          basedOnDependencyAnalysis: false
        ),
      ],
      dependencies: AppPackages.targetDependencies,
      settings: AppBuildSettings.settings
    )
  }
}
