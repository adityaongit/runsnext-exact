// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "BuildNotifierClientTests",
    platforms: [.macOS(.v14)],
    dependencies: [.package(path: "../Packages/RunsnextClient")],
    targets: [
        .testTarget(
            name: "BuildNotifierClientTests",
            dependencies: [.product(name: "RunsnextClient", package: "RunsnextClient")],
            path: "BuildNotifierTests"
        )
    ]
)
