// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "SimCam",
    platforms: [
        .macOS(.v15),
    ],
    products: [
        .library(name: "SimCamCore", targets: ["SimCamCore"]),
        .executable(name: "SimCam", targets: ["SimCamApp"]),
    ],
    targets: [
        .target(
            name: "SimCamCore",
            path: "Sources/SimCamCore"
        ),
        .executableTarget(
            name: "SimCamApp",
            dependencies: ["SimCamCore"],
            path: "Sources/SimCamApp"
        ),
        .testTarget(
            name: "SimCamCoreTests",
            dependencies: ["SimCamCore"],
            path: "Tests/SimCamCoreTests"
        ),
    ]
)
