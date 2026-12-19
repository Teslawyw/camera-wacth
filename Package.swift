// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "CameraWacth",
    defaultLocalization: "zh-Hans",
    platforms: [
        .macOS(.v14),
        .iOS(.v17)
    ],
    products: [
        .executable(name: "CameraWacth", targets: ["CameraWacth"]),
        .library(name: "CameraWacthCore", targets: ["CameraWacthCore"])
    ],
    targets: [
        .target(
            name: "CameraWacthCore",
            path: "Sources/CameraWacthCore",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .executableTarget(
            name: "CameraWacth",
            dependencies: ["CameraWacthCore"],
            path: "Sources/CameraWacth",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "CameraWacthCoreTests",
            dependencies: ["CameraWacthCore"],
            path: "Tests/CameraWacthCoreTests",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "CameraWacthAppTests",
            dependencies: ["CameraWacth", "CameraWacthCore"],
            path: "Tests/CameraWacthAppTests",
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
