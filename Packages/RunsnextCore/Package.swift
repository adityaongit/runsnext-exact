// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "RunsnextCore",
    platforms: [.macOS(.v14), .iOS("26.0")],
    products: [.library(name: "RunsnextCore", targets: ["RunsnextCore"])],
    targets: [
        .target(name: "RunsnextCore"),
        .testTarget(name: "RunsnextCoreTests", dependencies: ["RunsnextCore"])
    ]
)
