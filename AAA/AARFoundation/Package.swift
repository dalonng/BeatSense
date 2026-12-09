// swift-tools-version: 6.4

import CompilerPluginSupport
import PackageDescription

let package = Package(
  name: "AARFoundation",
  platforms: [.iOS(.v26), .macOS(.v26)],
  products: [
    .library(name: "AARFoundation", targets: ["AARFoundation"]),
  ],
  dependencies: [
    .package(url: "https://github.com/apple/swift-log.git", exact: "1.15.1"),
    .package(url: "https://github.com/swiftlang/swift-syntax", exact: "604.0.0"),
  ],
  targets: [
    .target(
      name: "AARFoundation",
      dependencies: ["AARFoundationMacros", .product(name: "Logging", package: "swift-log")],
      path: "Sources"
    ),
    .macro(
      name: "AARFoundationMacros",
      dependencies: [
        .product(name: "SwiftCompilerPlugin", package: "swift-syntax"),
        .product(name: "SwiftParser", package: "swift-syntax"),
        .product(name: "SwiftSyntax", package: "swift-syntax"),
        .product(name: "SwiftSyntaxBuilder", package: "swift-syntax"),
        .product(name: "SwiftSyntaxMacros", package: "swift-syntax"),
      ],
      path: "Macros"
    ),
    .testTarget(
      name: "AARFoundationTests",
      dependencies: ["AARFoundation", .product(name: "Logging", package: "swift-log")]
    ),
  ]
)
