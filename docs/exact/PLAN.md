# runsnext on Exact

Goal: one runsnext app, written once with [Exact](https://github.com/expo/exact), Expo's Rust-based, agent-native app framework, that runs on Android and iOS first, then macOS and the web.

- Android signs in with **Google only**.
- iOS signs in with **Apple only**. Exact has no Google sign-in on Apple platforms.
- The existing SwiftUI iOS and Mac apps stay in the repo, unchanged, until the Exact app matches them. Then they are removed.

This is also an experiment: we want to know how fast an Exact app feels compared with a native one, so the plan ends with measurements, not opinions.

## Architecture

```mermaid
flowchart LR
    C["CircleCI"] -->|signed events| S["runsnext backend<br/>Hono · Neon · Vercel Queues"]
    V["Vercel"] -->|signed events| S
    S -->|FCM| A["Android<br/>Exact app"]
    S -->|APNs| I["iOS<br/>Exact app"]
    S -.->|APNs, until removed| L["SwiftUI iPhone and Mac<br/>legacy"]
    A -->|"/v1 API<br/>Google ID token"| S
    I -->|"/v1 API<br/>Apple ID token"| S
```

```mermaid
flowchart TB
    subgraph app["app/ (one Exact app)"]
        UI["app.contract<br/>screens in Contract"] --> DATA["app.ts<br/>data seam, TypeScript on Hermes"]
        DATA --> DOMAIN["domain/<br/>ported Swift policies"]
        DATA --> PKG["@exact/sign-in · @exact/push · @exact/widgets<br/>encrypted secrets · SQLite cache"]
    end
    DOMAIN -. tested against .-> FIX["contracts/examples/*.json"]
    DATA -->|fetch| API["backend /v1"]
    app --> AND["Android build<br/>Material 3, painted"]
    app --> IOS["iOS build<br/>UIKit"]
```

## Decisions

| Decision | Choice | Why |
| --- | --- | --- |
| Framework | Exact (pre-1.0, built from a checkout) | The experiment. One source for Android and iOS, with Google and Apple sign-in, FCM and APNs push, encrypted secrets, SQLite and widgets built in. |
| Platforms | Android and iOS first; macOS and web later | Android is the reason for the fork; iOS comes from the same source. |
| Design | Each platform looks native. iOS follows the original SwiftUI design; Android follows [Material 3](https://m3.material.io/) | Same screens, content and status colors on both. On Android: Material 3 color roles with dynamic color, 48 dp touch targets, content descriptions on controls, layouts that adapt to tablets and foldables (see the [mobile-android-design skill](https://github.com/wshobson/agents/blob/main/plugins/ui-design/skills/mobile-android-design/SKILL.md)). Exact already draws Material 3 bars, buttons, ripples and predictive Back. |
| Sign-in | Google on Android, Apple on iOS, chosen by platform | Exact offers only Google on Android and only Apple on iOS. |
| Account linking | None for now: a Google account and an Apple account are separate runsnext accounts | Apple often hides the real email, so matching by email is unreliable. Revisit if needed. |
| Push | FCM on Android, APNs on iOS; the backend routes by registration | Done in phase 1. |
| Shared logic | Plain TypeScript in `app/domain/`, ported from the Swift packages | Done in phase 3. The JSON fixtures in `contracts/examples/` prove the port matches. |
| Legacy apps | Keep `ios/`, `macos/`, `Packages/` until the Exact app matches them | Current iPhone users keep working. |
| Exact checkout | `~/personal/exact`, pinned to one commit in `app/EXACT_COMMIT` | Exact changes daily; a pin keeps builds reproducible. |

## Phases

### 1. Backend: Google sign-in and FCM — done

`POST /v1/auth/google`, migration `010_google_fcm.sql`, `src/fcm.ts`, push routed by registration. Apple sign-in and APNs unchanged.

### 2. Exact toolchain and app skeleton — done

- Rust, Bun 1.4.2, Exact checkout, `bun scripts/exact.mjs setup`.
- `exact new`, run on the Android emulator, skeleton screens with demo data.
- Renamed `android/` to `app/` and `docs/android/` to `docs/exact/` once the app became multi-platform.

### 3. Domain port — done

`app/domain/`: wire types, decoding, grouping, merged cards, deploy holds and presentation policies, 89 tests.

### 4. Screens and data (Contract + `app.ts`)

Screens are done on Android with the demo workspace (see [ANDROID-DESIGN.md](ANDROID-DESIGN.md)): sign-in, Projects, Project, Run details, Activity and Settings, with 13 UI tests and a confirm dialog before Deploy, Approve and Reject. Still to do:

- API client with session refresh; session tokens in Exact's encrypted secrets.
- Sign-in screen that shows Google on Android and Apple on iOS.
- Offline cache in SQLite with a "last updated" time.
- Actions: approve, reject, retry, cancel, deploy (with optional `env`), using idempotency keys.
- Per-project follow mode and notification preferences.
- Notification wording that does not say "iPhone" on Android.

### 5. iOS build — started

The app builds with Xcode 27.3 and runs on the iOS 27.3 simulator with demo data; the 14 UI tests pass there. Still to do:


- Build and run the same app on the iOS Simulator, then a device.
- Apple sign-in through `@exact/sign-in`, APNs through `@exact/push`.
- Needs Swift 6.4+ and the iOS 27.1 SDK.

### 6. Platform extras

- Push registration and taps that open the matching run, on both platforms.
- Home-screen widget from the last saved snapshot, on both platforms.
- Running build: an ongoing progress notification on Android. Live Activities on iOS have no Exact package yet; check later.

### 7. Measure

- Cold start, scroll smoothness on a 500-run list, and time from action tap to updated status, on both platforms, against the SwiftUI app on iOS.
- Write the results in `docs/exact/MEASUREMENTS.md`.

### 8. Docs and screenshots — started

- README rewritten for the Exact app; Android screenshots in `docs/images/android/`.
- Still to do: iOS screenshots after phase 5, and retire the SwiftUI docs when the legacy apps go.

### Later

- macOS (Exact uses AppKit) to replace the SwiftUI Mac app, including the menu bar.
- Web build.

## Risks

- Exact is pre-1.0 and changes daily; a pinned commit may still need upgrades by hand.
- Exact's Android look is drawn on a canvas with Material 3 styling; parity and TalkBack checks are still in progress upstream.
- A first native build takes 10 to 15 minutes.
- iOS loses Live Activities until Exact supports them.

## Out of scope for now

- Apple sign-in on Android, Google sign-in on iOS.
- Linking Apple and Google accounts.
