// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PosteriorCore",
    platforms: [
        .iOS(.v18),
        .macOS(.v14),
    ],
    products: [
        .library(name: "PosteriorCore", targets: ["PosteriorCore"]),
    ],
    targets: [
        .target(name: "PosteriorCore"),
        .testTarget(
            name: "PosteriorCoreTests",
            dependencies: ["PosteriorCore"]
        ),
    ]
)
