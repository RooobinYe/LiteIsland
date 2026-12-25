// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "LiteIsland",
    platforms: [
        .macOS(.v26),
    ],
    products: [
        .library(name: "LiteIslandCore", targets: ["LiteIslandCore"]),
        .executable(name: "LiteIsland", targets: ["LiteIsland"]),
        .executable(name: "liteisland-bridge", targets: ["LiteIslandBridge"]),
    ],
    targets: [
        .target(
            name: "LiteIslandCore",
            path: "Sources/LiteIslandCore"
        ),
        .target(
            name: "LiteIslandTransport",
            dependencies: ["LiteIslandCore"],
            path: "Sources/LiteIslandTransport"
        ),
        .executableTarget(
            name: "LiteIsland",
            dependencies: ["LiteIslandCore"],
            path: "Sources/LiteIsland"
        ),
        .executableTarget(
            name: "LiteIslandBridge",
            dependencies: ["LiteIslandCore", "LiteIslandTransport"],
            path: "Sources/LiteIslandBridge"
        ),
        .testTarget(
            name: "LiteIslandCoreTests",
            dependencies: ["LiteIslandCore"],
            path: "Tests/LiteIslandCoreTests"
        ),
        .testTarget(
            name: "LiteIslandTransportTests",
            // LiteIslandBridge is listed so the real binary is built before the integration tests run it.
            dependencies: ["LiteIslandCore", "LiteIslandTransport", "LiteIslandBridge"],
            path: "Tests/LiteIslandTransportTests"
        ),
    ]
)
