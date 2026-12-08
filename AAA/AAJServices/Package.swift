// swift-tools-version: 6.4

import PackageDescription

let package = Package(
  name: "AAJServices",
  platforms: [.iOS(.v27)],
  products: [
    .library(name: "AAJServices", targets: ["AAJServices"]),
  ],
  dependencies: [
    .package(url: "https://github.com/pointfreeco/swift-dependencies.git", from: "1.17.2", traits: []),
    .package(path: "../AAKHealthKit"),
    .package(path: "../AAMStorages"),
    .package(path: "../AANModels"),
  ],
  targets: [
    .target(
      name: "AAJServices",
      dependencies: [
        "AAKHealthKit",
        "AAMStorages",
        "AANModels",
        .product(name: "Dependencies", package: "swift-dependencies"),
      ],
      path: "Sources"
    ),
    .testTarget(
      name: "AAJServicesTests",
      dependencies: [
        "AAJServices",
        "AAKHealthKit",
        "AAMStorages",
        "AANModels",
        .product(name: "Dependencies", package: "swift-dependencies"),
      ]
    ),
  ]
)
