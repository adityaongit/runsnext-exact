// swift-tools-version: 5.9
import PackageDescription

/// The look both apps share: colors, type roles, status glyphs and the small tags on a run row.
/// The Mac menu and the iPhone dashboard draw the same pieces from here, so they cannot drift.
let package = Package(
    name: "RunsnextDesign",
    platforms: [.macOS(.v14), .iOS("26.0")],
    products: [.library(name: "RunsnextDesign", targets: ["RunsnextDesign"])],
    dependencies: [.package(path: "../RunsnextCore"), .package(path: "../RunsnextClient")],
    targets: [
        .target(name: "RunsnextDesign", dependencies: ["RunsnextCore", "RunsnextClient"]),
        .testTarget(name: "RunsnextDesignTests", dependencies: ["RunsnextDesign"])
    ]
)
