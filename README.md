# Build Notifier for iPhone

A native iOS 26+ app for CircleCI builds and Vercel deployments, with Liquid Glass navigation, build actions, notifications, Home Screen widgets, and Live Activities.

The app signs in with Apple and connects to a Vercel-hosted API. The server monitors watched projects and sends APNs updates while the app is closed. CircleCI uses personal API tokens; Vercel supports integration OAuth and token setup.

## Get started

- [iOS app and Xcode configuration](ios/README.md)
- [Backend, database, and provider setup](backend/README.md)
- [TestFlight and release validation](docs/ios-release.md)

The app starts with setup guidance until an API origin is configured. Real accounts, Apple signing, and backend credentials are required for the live service; local tests use isolated fixtures.

## Repository

| Path | Purpose |
| --- | --- |
| `ios/` | SwiftUI iPhone app, widgets, Live Activities, XcodeGen project, and tests |
| `backend/` | Hono API, PostgreSQL migrations, polling workers, APNs, and tests |
| `Packages/BuildNotifierCore/` | Portable Swift provider models, statuses, and repository grouping |
| `contracts/examples/` | Shared JSON examples decoded by the clients |
| `docs/ios-release.md` | Configuration and signed-device validation |

```sh
swift test --package-path Packages/BuildNotifierCore
swift test --package-path ios
npm --prefix backend ci
npm --prefix backend run check
npm --prefix backend test
./scripts/generate-ios-project.sh
open ios/BuildNotifier.xcodeproj
```

Xcode 26+ and XcodeGen are required for the iOS project. Node.js 22+ is required for the backend. The generated Xcode project is ignored; `ios/project.yml` and the checked-in configuration files are its source of truth.

## Beta scope

The free beta supports ten watched projects per account by default. CircleCI actions include approval, retry, cancellation, and branch deployment. Widgets show saved summaries and freshness; Live Activities can follow running builds. Public release requires the signed-device and service validation described in the release guide.

Automatic approvals, billing, native log streaming, dedicated iPad layouts, and Mac account synchronization are deferred.

## Origin

The shared Swift models, grouping behavior, and app artwork derive from [Build Notifier for macOS](https://github.com/anuj-delta/build-notifier-mac), commit `1310489`. This is a separate iOS repository; the macOS application continues in its original repository. The original MIT notice is retained in [LICENSE](LICENSE).
