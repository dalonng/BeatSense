// swift-tools-version: 6.4

import PackageDescription

let package = Package(
  name: "AAJServices",
  platforms: [.iOS(.v27)],
  products: [
    .library(name: "AAJServices", targets: ["AAJServices"]),
  ],
  dependencies: [
    .package(path: "../AAKHealthKit"),
    .package(path: "../AANModels"),
  ],
  targets: [
    .target(name: "AAJServices", dependencies: ["AAKHealthKit", "AANModels"], path: "Sources"),
    .testTarget(name: "AAJServicesTests", dependencies: ["AAJServices", "AANModels"]),
  ]
)
