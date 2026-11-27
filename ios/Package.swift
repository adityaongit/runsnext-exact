// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "RunsnextiOSClientTests",
    platforms: [.macOS(.v14)],
    dependencies: [.package(path: "../Packages/RunsnextClient")],
    targets: [
        .testTarget(
            name: "RunsnextClientTests",
            dependencies: [.product(name: "RunsnextClient", package: "RunsnextClient")],
            path: "RunsnextTests"
        )
    ]
)
