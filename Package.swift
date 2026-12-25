// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Muse360Kit",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
        .tvOS(.v17),
    ],
    products: [
        .library(name: "Muse360Core", targets: ["Muse360Core"]),
    ],
    targets: [
        .target(
            name: "Muse360Core",
            path: "Sources/Muse360Core"
        ),
        .testTarget(
            name: "Muse360CoreTests",
            dependencies: ["Muse360Core"],
            path: "Tests/Muse360CoreTests"
        ),
    ]
)
