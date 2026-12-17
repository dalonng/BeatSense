// swift-tools-version: 6.4

import PackageDescription

let package = Package(
  name: "AAAFeatures",
  defaultLocalization: "en",
  platforms: [.iOS(.v27)],
  products: [
    .library(name: "AAAFeatures", targets: ["AAAFeatures"]),
  ],
  traits: ["AABDEVELOP"],
  dependencies: [
    .package(path: "../AABDevelop"),
    .package(
      path: "../AACUseCases",
      traits: [.trait(name: "AABDEVELOP", condition: .when(traits: ["AABDEVELOP"]))]
    ),
    .package(path: "../AAGComponents"),
    .package(path: "../AALObservability"),
    .package(path: "../AANModels"),
    .package(path: "../AAODesignSystem"),
    .package(path: "../AARFoundation"),
  ],
  targets: [
    .target(
      name: "AAAFeatures",
      dependencies: [
        .product(name: "AABDevelop", package: "AABDevelop", condition: .when(traits: ["AABDEVELOP"])),
        "AACUseCases",
        "AAGComponents",
        "AALObservability",
        "AANModels",
        "AAODesignSystem",
        "AARFoundation",
      ],
      path: ".",
      exclude: ["Tests"],
      sources: ["Sources"],
      resources: [.process("Resources")]
    ),
    .testTarget(
      name: "AAAFeaturesTests",
      dependencies: [
        "AAAFeatures",
        "AACUseCases",
        "AANModels",
        "AARFoundation",
      ]
    ),
  ]
)
