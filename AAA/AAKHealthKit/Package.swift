// swift-tools-version: 6.4

import PackageDescription

let package = Package(
  name: "AAKHealthKit",
  platforms: [.iOS(.v27)],
  products: [
    .library(name: "AAKHealthKit", targets: ["AAKHealthKit"]),
  ],
  dependencies: [
    .package(path: "../AANModels"),
  ],
  targets: [
    .target(name: "AAKHealthKit", dependencies: ["AANModels"], path: "Sources"),
    .testTarget(name: "AAKHealthKitTests", dependencies: ["AAKHealthKit", "AANModels"]),
  ]
)
