# Repository guidelines

## Structure

- `ios/BuildNotifier/`: SwiftUI iPhone application.
- `ios/BuildNotifierWidgets/` and `ios/Shared/`: WidgetKit, ActivityKit, and shared extension code.
- `Packages/BuildNotifierCore/`: portable Swift models and repository grouping, imported from the macOS app.
- `backend/`: TypeScript Hono API, PostgreSQL, scheduled polling, queues, and APNs.
- `contracts/examples/`: wire-format fixtures shared by backend and iOS tests.

## Working rules

- Check `git status --short --branch` before edits. Preserve unrelated work.
- Generate the Xcode project with `./scripts/generate-ios-project.sh`; edit `ios/project.yml`, not generated project files.
- Swift uses four spaces and async/await. Keep SwiftUI views focused; prefer native Liquid Glass controls on iOS 26+.
- Keep provider secrets on the server, account sessions in Keychain, and logs free of credentials.
- All backend records and action requests must be scoped to the authenticated account. Do not retry ambiguous provider mutations automatically.
- Preserve JSON contract compatibility when changing routes or Swift transport types. Update shared examples and tests together.
- Do not commit `.env` files, Apple keys, local signing settings, generated builds, or dependency directories.

## Verification

```sh
swift test --package-path Packages/BuildNotifierCore
swift test --package-path ios
npm --prefix backend run check
npm --prefix backend test
./scripts/generate-ios-project.sh
xcodebuild build-for-testing -project ios/BuildNotifier.xcodeproj -scheme BuildNotifier -destination 'generic/platform=iOS Simulator' -derivedDataPath build/ios CODE_SIGNING_ALLOWED=NO
```

Use an installed iPhone simulator to run the iOS test scheme. Physical-device APNs, Apple sign-in, widgets, and Live Activity checks require the configured developer team and service credentials; compilation alone does not verify them.
