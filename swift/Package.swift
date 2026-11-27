// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "BookEcho",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "BookEchoCore",
            targets: ["BookEchoCore"]
        ),
        .executable(
            name: "BookEcho",
            targets: ["BookEcho"]
        )
    ],
    targets: [
        .target(
            name: "BookEchoCore",
            path: "Sources/BookEchoCore",
            linkerSettings: [
                .linkedLibrary("sqlite3"),
                .linkedLibrary("z")
            ]
        ),
        .executableTarget(
            name: "BookEcho",
            dependencies: ["BookEchoCore"],
            path: "Sources/BookEchoApp"
        ),
        .testTarget(
            name: "BookEchoCoreTests",
            dependencies: ["BookEchoCore"],
            path: "Tests/BookEchoCoreTests"
        )
    ]
)
