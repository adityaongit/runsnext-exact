// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "RunsnextClient",
    platforms: [.macOS(.v14), .iOS("26.0")],
    products: [.library(name: "RunsnextClient", targets: ["RunsnextClient"])],
    dependencies: [.package(path: "../BuildNotifierCore")],
    targets: [
        .target(name: "RunsnextClient", dependencies: ["BuildNotifierCore"])
    ]
)
