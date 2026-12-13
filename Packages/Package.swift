// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "FluxCore",
    defaultLocalization: "en",
    platforms: [
        .iOS(.v17),
        .tvOS(.v17)
    ],
    products: [
        .library(name: "FluxCore", targets: ["FluxCore"])
    ],
    targets: [
        .target(name: "FluxCore"),
        .testTarget(name: "FluxCoreTests", dependencies: ["FluxCore"])
    ]
)
