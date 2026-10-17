// swift-tools-version: 5.9
import PackageDescription

// Host-runnable contract and transport tests; the application itself uses the Xcode project.
let package = Package(
    name: "BuildNotifierClient",
    platforms: [.macOS(.v14)],
    dependencies: [.package(path: "../Packages/BuildNotifierCore")],
    targets: [
        .target(name: "BuildNotifierClient", dependencies: [.product(name: "BuildNotifierCore", package: "BuildNotifierCore")], path: "BuildNotifier", exclude: ["App", "Views", "Assets.xcassets", "Info.plist", "BuildNotifier.entitlements", "PrivacyInfo.xcprivacy", "Services/AppConfiguration.swift", "Services/AppleSignIn.swift", "Services/LiveActivityManager.swift"], sources: ["Models/APIModels.swift", "Models/AppRoute.swift", "Models/NotificationState.swift", "Models/SetupProgress.swift", "Models/ProjectPresentation.swift", "Services/APIClient.swift", "Services/SessionVault.swift", "Services/CacheStore.swift"]),
        .testTarget(name: "BuildNotifierClientTests", dependencies: ["BuildNotifierClient"], path: "BuildNotifierTests")
    ]
)
