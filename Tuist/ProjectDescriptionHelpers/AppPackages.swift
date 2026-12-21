import ProjectDescription

public enum AppPackages {
  private static let packageNames = [
    "AAAFeatures",
    AppSettings.isDevelopEnabled ? "AABDevelop" : nil,
    "AACUseCases",
    "AAGComponents",
    "AAJServices",
    "AAKHealthKit",
    "AALObservability",
    "AAMStorages",
    "AANModels",
    "AAODesignSystem",
    "AAPConfigurations",
    "AARFoundation",
  ].compactMap(\.self)

  public static var projectPackages: [Package.Dependency] {
    packageNames.map { name in
      if AppSettings.isDevelopEnabled, name == "AAAFeatures" {
        return .package(path: "AAA/\(name)", traits: ["AABDEVELOP"])
      }
      return .package(path: "AAA/\(name)")
    }
  }

  public static var targetDependencies: [TargetDependency] {
    packageNames.map { .package(product: $0) }
  }
}
