// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Tether",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "TetherCore", targets: ["TetherCore"]),
        .executable(name: "TetherApp", targets: ["TetherApp"])
    ],
    targets: [
        .target(
            name: "TetherCore",
            path: "Sources/TetherCore"
        ),
        .executableTarget(
            name: "TetherApp",
            dependencies: ["TetherCore"],
            path: "Sources/TetherApp",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("Metal"),
                .linkedFramework("MetalKit"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("GameController"),
                .linkedFramework("CoreHaptics")
            ]
        ),
        .testTarget(
            name: "TetherCoreTests",
            dependencies: ["TetherCore"],
            path: "Tests/TetherCoreTests"
        )
    ]
)
