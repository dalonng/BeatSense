// swift-tools-version: 6.4

import PackageDescription

let package = Package(
  name: "AAKHealthKit",
  platforms: [.iOS(.v27)],
  products: [
    .library(name: "AAKHealthKit", targets: ["AAKHealthKit"]),
  ],
  dependencies: [
    .package(url: "https://github.com/pointfreeco/swift-dependencies.git", from: "1.17.2", traits: []),
    .package(path: "../AANModels"),
  ],
  targets: [
    .target(
      name: "AAKHealthKit",
      dependencies: ["AANModels", .product(name: "Dependencies", package: "swift-dependencies")],
      path: "Sources"
    ),
    .testTarget(name: "AAKHealthKitTests", dependencies: ["AAKHealthKit", "AANModels"]),
  ]
)
