// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Tremor",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(
            name: "TremorCore",
            targets: ["TremorCore"]
        ),
        .executable(
            name: "Tremor",
            targets: ["TremorApp"]
        )
    ],
    targets: [
        .target(
            name: "TremorCore"
        ),
        .executableTarget(
            name: "TremorApp",
            dependencies: ["TremorCore"]
        ),
        .testTarget(
            name: "TremorCoreTests",
            dependencies: ["TremorCore"]
        )
    ]
)
