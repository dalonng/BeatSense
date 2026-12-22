// swift-tools-version: 6.4

import PackageDescription

let package = Package(
  name: "AACUseCases",
  platforms: [.iOS(.v27)],
  products: [
    .library(name: "AACUseCases", targets: ["AACUseCases"]),
  ],
  dependencies: [
    .package(url: "https://github.com/pointfreeco/swift-dependencies.git", from: "1.17.2", traits: []),
    .package(path: "../AAJServices"),
    .package(path: "../AAMStorages"),
    .package(path: "../AANModels"),
    .package(path: "../AARFoundation"),
  ],
  targets: [
    .target(
      name: "AACUseCases",
      dependencies: [
        "AAJServices", "AANModels", "AARFoundation",
        .product(name: "Dependencies", package: "swift-dependencies"),
      ],
      path: ".",
      exclude: ["Tests"],
      sources: ["Sources"],
      resources: [.copy("Resources/HealthReferences")]
    ),
    .testTarget(
      name: "AACUseCasesTests",
      dependencies: [
        "AACUseCases", "AAJServices", "AAMStorages", "AANModels",
        .product(name: "Dependencies", package: "swift-dependencies"),
      ]
    ),
  ]
)
