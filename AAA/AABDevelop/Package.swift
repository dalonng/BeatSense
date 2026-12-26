// swift-tools-version: 6.4

import PackageDescription

let package = Package(
  name: "AABDevelop",
  defaultLocalization: "en",
  platforms: [.iOS(.v27)],
  products: [
    .library(name: "AABDevelop", targets: ["AABDevelop"]),
  ],
  dependencies: [
    .package(path: "../AACUseCases"),
    .package(path: "../AAKHealthKit"),
    .package(path: "../AANModels"),
  ],
  targets: [
    .target(
      name: "AABDevelop",
      dependencies: ["AACUseCases", "AAKHealthKit", "AANModels"],
      path: ".",
      exclude: ["Tests"],
      sources: ["Sources"],
      resources: [.process("Resources")]
    ),
    .testTarget(
      name: "AABDevelopTests",
      dependencies: ["AABDevelop", "AACUseCases", "AAKHealthKit"]
    ),
  ]
)
