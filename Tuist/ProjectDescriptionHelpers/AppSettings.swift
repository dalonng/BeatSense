import ProjectDescription

public enum AppSettings {
  public static let projectName = "BeatSense"
  public static let teamId = Environment.developmentTeam.getString(default: "")
  public static let localizations = [
    "de",
    "en",
    "es",
    "fr",
    "ja",
    "ko",
    "zh-Hans",
    "zh-Hant",
  ]

  static let isDevelopEnabled = Environment.enableDevelop.getBoolean(default: false)

  static let bundleId = "com.mototo.beatsense"
  static let deploymentTarget = "27.0"
  static let marketingVersion = "1.0"
  static let buildNumber = Environment.buildNumber.getString(default: "1")
}
