// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "BuildNotifierCore",
    platforms: [.macOS(.v14), .iOS("26.0")],
    products: [.library(name: "BuildNotifierCore", targets: ["BuildNotifierCore"])],
    targets: [
        .target(name: "BuildNotifierCore"),
        .testTarget(name: "BuildNotifierCoreTests", dependencies: ["BuildNotifierCore"])
    ]
)
