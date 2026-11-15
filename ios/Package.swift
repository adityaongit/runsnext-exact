// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "BuildNotifierClient",
    platforms: [.macOS(.v14)],
    dependencies: [.package(path: "../Packages/BuildNotifierCore")],
    targets: [
        .target(
            name: "BuildNotifierClient",
            dependencies: [.product(name: "BuildNotifierCore", package: "BuildNotifierCore")],
            path: ".",
            exclude: [
                "BuildNotifier/App", "BuildNotifier/UI", "BuildNotifier/Assets.xcassets",
                "BuildNotifier/Info.plist", "BuildNotifier/BuildNotifier.entitlements", "BuildNotifier/PrivacyInfo.xcprivacy",
                "BuildNotifier/Services/Platform",
                "BuildNotifier/Features/Activity/UI", "BuildNotifier/Features/Builds/UI",
                "BuildNotifier/Features/Connections/UI", "BuildNotifier/Features/Notifications/UI",
                "BuildNotifier/Features/Projects/UI", "BuildNotifier/Features/Settings/UI", "BuildNotifier/Features/Setup/UI",
                "Shared/Platform", "Shared/Presentation", "BuildNotifierWidgets", "BuildNotifierTests", "BuildNotifierUITests", "Config",
                "BuildNotifier.xcodeproj", "README.md", "project.yml"
            ],
            sources: [
                "Shared/Contracts", "BuildNotifier/Services/Portable",
                "BuildNotifier/Features/Builds/Domain", "BuildNotifier/Features/Notifications/Domain",
                "BuildNotifier/Features/Projects/Domain", "BuildNotifier/Features/Setup/Domain"
            ]
        ),
        .testTarget(name: "BuildNotifierClientTests", dependencies: ["BuildNotifierClient"], path: "BuildNotifierTests")
    ]
)
