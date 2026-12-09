// swift-tools-version: 6.4

import PackageDescription

let package = Package(
  name: "AALObservability",
  platforms: [.iOS(.v27)],
  products: [
    .library(name: "AALObservability", targets: ["AALObservability"]),
  ],
  dependencies: [
    .package(url: "https://github.com/apple/swift-log.git", exact: "1.15.1"),
    .package(url: "https://github.com/openobserve/openobserve-sdk-ios.git", exact: "0.1.0"),
    .package(path: "../AARFoundation"),
  ],
  targets: [
    .target(
      name: "AALObservability",
      dependencies: [
        "AARFoundation",
        .product(name: "Logging", package: "swift-log"),
        .product(name: "OpenObserveCore", package: "openobserve-sdk-ios"),
        .product(name: "OpenObserveLogs", package: "openobserve-sdk-ios"),
        .product(name: "OpenObserveRUM", package: "openobserve-sdk-ios"),
      ]
    ),
    .testTarget(
      name: "AALObservabilityTests",
      dependencies: [
        "AALObservability",
        .product(name: "Logging", package: "swift-log"),
        .product(name: "OpenObserveLogs", package: "openobserve-sdk-ios"),
      ]
    ),
  ]
)
