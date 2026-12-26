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
        .target(
            name: "LiteIslandFocus",
            dependencies: ["LiteIslandCore"],
            path: "Sources/LiteIslandFocus"
        ),
        .target(
            name: "LiteIslandProviders",
            dependencies: ["LiteIslandCore"],
            path: "Sources/LiteIslandProviders"
        ),
        .target(
            // Deliberately without dependencies: the notch shell knows nothing about sessions.
            name: "LiteIslandChrome",
            path: "Sources/LiteIslandChrome"
        ),
        .target(
            name: "LiteIslandUI",
            dependencies: ["LiteIslandCore"],
            path: "Sources/LiteIslandUI"
        ),
        .executableTarget(
            name: "LiteIsland",
            // LiteIslandBridge is listed so that building the app also builds the helper it installs.
            dependencies: [
                "LiteIslandBridge", "LiteIslandCore", "LiteIslandTransport", "LiteIslandProviders", "LiteIslandFocus",
                "LiteIslandChrome", "LiteIslandUI",
            ],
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
        .testTarget(
            name: "LiteIslandProvidersTests",
            dependencies: ["LiteIslandCore", "LiteIslandTransport", "LiteIslandProviders"],
            path: "Tests/LiteIslandProvidersTests",
            resources: [.copy("Fixtures")]
        ),
        .testTarget(
            name: "LiteIslandFocusTests",
            dependencies: ["LiteIslandCore", "LiteIslandFocus"],
            path: "Tests/LiteIslandFocusTests"
        ),
        .testTarget(
            name: "LiteIslandChromeTests",
            dependencies: ["LiteIslandChrome"],
            path: "Tests/LiteIslandChromeTests"
        ),
        .testTarget(
            name: "LiteIslandUITests",
            // LiteIslandChrome is needed to render snapshots inside the real notch shape.
            dependencies: ["LiteIslandCore", "LiteIslandChrome", "LiteIslandUI"],
            path: "Tests/LiteIslandUITests"
        ),
        .testTarget(
            name: "LiteIslandTests",
            dependencies: ["LiteIsland", "LiteIslandCore", "LiteIslandTransport", "LiteIslandUI"],
            path: "Tests/LiteIslandTests"
        ),
    ]
)
