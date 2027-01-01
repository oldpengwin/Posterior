// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "LessWrongCore",
    platforms: [
        .iOS(.v18),
        .macOS(.v14),
    ],
    products: [
        .library(name: "LessWrongCore", targets: ["LessWrongCore"]),
    ],
    targets: [
        .target(name: "LessWrongCore"),
        .testTarget(
            name: "LessWrongCoreTests",
            dependencies: ["LessWrongCore"]
        ),
    ]
)
