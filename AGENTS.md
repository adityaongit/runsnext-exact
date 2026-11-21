# Repository guidelines

## Structure

- `ios/BuildNotifier/App/`: composition, account lifecycle, navigation, and Debug fixtures.
- `ios/BuildNotifier/Features/<Feature>/Domain/` and `UI/`: feature policies and SwiftUI screens/components. Keep reused components with their feature, rather than inside their first screen.
- `ios/BuildNotifier/Services/Platform/`: iPhone Apple platform adapters.
- `ios/BuildNotifier/UI/`: small components shared across unrelated features.
- `ios/BuildNotifierWidgets/`: widget rendering from the last saved snapshot.
- `ios/Shared/`: iOS status presentation, ActivityKit adapters, and App Group persistence.
- `macos/RunsnextMac/`: SwiftUI workspace, AppKit menu bar, and Mac platform adapters.
- `Packages/RunsnextClient/`: shared API transport, account state and cache, wire types, and build policies.
- `Packages/BuildNotifierCore/`: portable Swift models and repository grouping, imported from the macOS app.
- `backend/`: TypeScript Hono API, PostgreSQL, webhooks, queues, and APNs.
- `contracts/examples/`: wire-format fixtures shared by backend and iOS tests.
- `docs/architecture.md`: ownership and dependency map; `docs/untangle-decisions.md`: structural decisions and verification evidence.

## Working rules

- Check `git status --short --branch` before edits. Preserve unrelated work.
- Generate the Xcode project with `./scripts/generate-ios-project.sh`; edit `ios/project.yml`, not generated project files.
- Swift uses four spaces and async/await. Keep SwiftUI views focused; prefer native Liquid Glass controls on iOS 26+.
- Keep provider secrets on the server, account sessions in Keychain, and logs free of credentials.
- All backend records and action requests must be scoped to the authenticated account. Do not retry ambiguous provider mutations automatically.
- Preserve JSON contract compatibility when changing routes or Swift transport types. Update shared examples and tests together.
- Route authentication is explicit: public, session, and widget groups must retain their credential scope when handlers move.
- Provider credentials and saved-token reconnect policy belong to the connection boundary. Action idempotency and reconciliation belong to the action boundary. Queue adapters own topics, payload validation, and delivery retries.
- After a mutation, invalidate the affected resource before awaiting a fresh load. Ordinary readers may share an in-flight load; account transitions invalidate all account work and caches.
- Do not commit `.env` files, Apple keys, local signing settings, generated builds, or dependency directories.

## Verification

```sh
swift test --package-path Packages/BuildNotifierCore
swift test --package-path ios
npm --prefix backend run check
npm --prefix backend test
./scripts/generate-ios-project.sh
xcodebuild build-for-testing -project ios/BuildNotifier.xcodeproj -scheme BuildNotifier -destination 'generic/platform=iOS Simulator' -derivedDataPath build/ios CODE_SIGNING_ALLOWED=NO
xcodebuild test -project ios/BuildNotifier.xcodeproj -scheme RunsnextMac -destination 'platform=macOS' -derivedDataPath build/macos CODE_SIGNING_ALLOWED=NO
```

Use an installed iPhone simulator to run the iOS test scheme. Physical-device APNs, Apple sign-in, widgets, and Live Activity checks require the configured developer team and service credentials; compilation alone does not verify them.
