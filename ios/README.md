# runsnext for iPhone

An iOS 26+ SwiftUI app for CircleCI builds and Vercel deployments, with a WidgetKit extension and ActivityKit support. Native navigation, tab bars, sheets, and glass buttons use the system Liquid Glass appearance. Content remains on readable system surfaces.

## Open and configure

Requirements: Xcode 26 or newer, an iOS 26+ Simulator runtime or physical iPhone, and XcodeGen (`brew install xcodegen`). Generate the project from the committed spec before opening it, and regenerate after changing the spec:

```sh
./scripts/generate-ios-project.sh
open ios/Runsnext.xcodeproj
```

Copy `ios/Config/Local.xcconfig.example` to `ios/Config/Local.xcconfig` and set:

- `RUNSNEXT_DEVELOPMENT_TEAM`: your Apple Developer team.
- `RUNSNEXT_BUNDLE_ID`: the registered iPhone App ID; default `com.fntune.runsnext`. The widget ID appends `.widgets`.
- `RUNSNEXT_APP_GROUP`: a registered App Group shared by the app and extension; default `group.com.fntune.runsnext`.
- `RUNSNEXT_API_BASE_URL`: deployed backend origin, using `https:/$()/host` because xcconfig interprets `//` as a comment. Do not add `/v1`.
- `RUNSNEXT_PRIVACY_URL` and `RUNSNEXT_SUPPORT_URL`: your published privacy and support pages.
- `RUNSNEXT_SENTRY_DSN` (optional): a Sentry client key for crash reports from Release builds. Leave it empty to turn reporting off.

Enable Sign in with Apple, Push Notifications, App Groups, and Keychain Sharing for the app. Enable the same App Group and the widget-reader Keychain group for the extension. The app's account session uses its private Keychain access group. Only a revocable, summary-reading widget token uses the shared group. Match the backend Apple audience and APNs bundle ID to `RUNSNEXT_BUNDLE_ID`. Debug uses APNs development entitlement and sends `sandbox` to the API; Release uses production.

Vercel token connections work by default. To enable the optional browser flow after configuring the backend integration, set `RunsnextVercelOAuthEnabled: true` under `targets.Runsnext.info.properties` in `ios/project.yml` and regenerate the project. Leave it absent or false until the integration is ready.

Sign-in sends an Apple identity token with a SHA-256 nonce and authorization code. Vercel browser authorization uses the registered backend callback and returns to `runsnext://oauth/complete`. The backend must verify OAuth state. CircleCI uses a personal API token. No server origin is baked into production, and a missing origin presents setup instructions instead of a fake account flow.

## Build and test

```sh
# Transport and contract tests run on a Mac without an iOS runtime.
swift test --package-path ios

# Compile the app, extension, and XCTest bundle without signing.
xcodebuild -project ios/Runsnext.xcodeproj -scheme RunsnextiOS \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath ios/DerivedData CODE_SIGNING_ALLOWED=NO build-for-testing

# Run tests after installing a matching Simulator runtime.
xcodebuild -project ios/Runsnext.xcodeproj -scheme RunsnextiOS \
  -destination 'platform=iOS Simulator,name=iPhone 17' test
```

The XCTest and host targets test the same portable production sources, including Live Activity content decoding against `contracts/examples`. Tests cover real DTO decoding, fractional and whole ISO timestamps, approval request IDs, safe links, unknown statuses, concurrent token refresh, session expiration, idempotency keys, account-bound caches, and obsolete reload results. See the [ownership map](../docs/architecture.md) before changing a feature boundary.

For a local UI preview, add `--demo` to the Debug scheme's launch arguments. This loads illustrative fixture builds; it is compiled out of Release, does not create an account, and refuses provider mutations. Live Activities require a real running build and account.

## Behavior and verification

- Projects groups watched projects and their latest branch runs into native sections. A saved workspace loads immediately. Foreground entry, explicit refreshes, relevant pushes, and completed actions can refresh the workspace.
- Build details expose jobs, safe HTTPS provider links, approval, retry, cancel, and optional CircleCI `env` deployment parameters. Confirmation always names the project, branch, and environment. Failed or uncertain provider results remain visible and retries preserve the same idempotency key.
- Repository and build details use a protected local cache with explicit freshness. Saved details cannot be used for actions while offline. Signing out/deleting clears caches, widget credentials, snapshots, and Live Activities.
- Push registration and notification taps route to authenticated build detail. Cold launch keeps the intended build until sign-in finishes.
- Widgets display the latest account-scoped snapshot saved by the app and its update time. Updated snapshots request a WidgetKit reload.
- Live Activities start from an active build's detail, register rotating ActivityKit push tokens, update on backend APNs events, and end on completion. Foregrounding retries token registration after connectivity failures. A stale activity says it is waiting for an update.

Before TestFlight, use a signed physical iPhone to verify Apple sign-in/revocation, both Vercel connection paths, CircleCI actions, denied permissions, token expiry, app-closed APNs delivery, notification cold launch, widget account isolation, Live Activity token rotation/completion, dark mode, large Dynamic Type, VoiceOver, and Reduce Motion. Xcode compilation and host tests do not verify those device/server integrations. Review the privacy manifest and App Store disclosures against the deployed service before release.
