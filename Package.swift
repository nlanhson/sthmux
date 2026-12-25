// swift-tools-version: 6.2
import PackageDescription

let package = Package(
  name: "sthmux",
  platforms: [.macOS("27.0")],
  dependencies: [.package(url: "https://github.com/swiftlang/swift-cmark.git", exact: "0.9.0")],
  targets: [
    .target(name: "SthmuxCore", dependencies: [
      .product(name: "cmark-gfm", package: "swift-cmark"),
      .product(name: "cmark-gfm-extensions", package: "swift-cmark"),
    ]),
    .target(
      name: "SthmuxApp",
      dependencies: ["SthmuxCore", "GhosttyKit"],
      swiftSettings: [.swiftLanguageMode(.v5)],
      linkerSettings: [
        .linkedLibrary("c++"),
        .linkedFramework("Metal"),
        .linkedFramework("MetalKit"),
        .linkedFramework("CoreText"),
        .linkedFramework("CoreGraphics"),
        .linkedFramework("CoreVideo"),
        .linkedFramework("QuartzCore"),
        .linkedFramework("IOSurface"),
        .linkedFramework("Carbon"),
      ]
    ),
    .executableTarget(name: "sthmux", dependencies: ["SthmuxApp"]),
    .executableTarget(name: "sthmux-hook", path: "Sources/SthmuxHook"),
    .binaryTarget(name: "GhosttyKit", path: "Vendor/GhosttyKit.xcframework"),
    .testTarget(name: "SthmuxCoreTests", dependencies: ["SthmuxCore"]),
    .target(name: "Setup", path: "Tests/Setup"),
    .testTarget(name: "SthmuxAppTests", dependencies: ["SthmuxApp", "Setup", "sthmux-hook"], swiftSettings: [.swiftLanguageMode(.v5)]),
  ]
)
