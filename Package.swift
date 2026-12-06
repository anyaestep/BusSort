// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "BusSort",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "BusSortKit",
            targets: ["BusSortKit"]
        ),
        .executable(
            name: "BusSortApp",
            targets: ["BusSortApp"]
        )
    ],
    targets: [
        .target(
            name: "BusSortKit",
            path: "Sources/BusSortKit"
        ),
        .executableTarget(
            name: "BusSortApp",
            dependencies: ["BusSortKit"],
            path: "Sources/BusSortApp"
        ),
        .testTarget(
            name: "BusSortTests",
            dependencies: ["BusSortKit"],
            path: "Tests/BusSortTests"
        )
    ]
)
