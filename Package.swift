// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PassSafe",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "PassSafeCore", targets: ["PassSafeCore"]),
        .executable(name: "PassSafe", targets: ["PassSafe"])
    ],
    targets: [
        .target(
            name: "PassSafeCore",
            path: "Sources/PassSafeCore"
        ),
        .executableTarget(
            name: "PassSafe",
            dependencies: ["PassSafeCore"],
            path: "Sources/PassSafe"
        ),
        .testTarget(
            name: "PassSafeTests",
            dependencies: ["PassSafeCore"],
            path: "Tests/PassSafeTests"
        )
    ]
)
