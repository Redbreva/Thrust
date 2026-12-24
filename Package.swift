// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Thrust",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "ThrustCore", targets: ["ThrustCore"]),
        .executable(name: "ThrustApp", targets: ["ThrustApp"])
    ],
    dependencies: [
        .package(url: "https://github.com/Redbreva/BBCGameKit.git", from: "1.3.0"),
    ],
    targets: [
        .target(
            name: "ThrustCore",
            dependencies: [.product(name: "BBCHighScores", package: "BBCGameKit")],
            path: "Sources/ThrustCore"
        ),
        .executableTarget(
            name: "ThrustApp",
            dependencies: [
                "ThrustCore",
                .product(name: "BBCController", package: "BBCGameKit"),
                .product(name: "BBCFrame", package: "BBCGameKit"),
                .product(name: "BBCAppShell", package: "BBCGameKit"),
            ],
            path: "Sources/ThrustApp",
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
            name: "ThrustCoreTests",
            dependencies: ["ThrustCore"],
            path: "Tests/ThrustCoreTests"
        )
    ]
)
