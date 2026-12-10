# Android app on Exact

Goal: an Android version of runsnext built with [Exact](https://github.com/expo/exact), Expo's Rust-based, agent-native app framework. Android signs in with **Google only**. iOS and Mac keep Sign in with Apple and stay unchanged.

This is also an experiment: we want to know how fast an Exact app feels on Android compared with a native one, so the plan ends with measurements, not opinions.

## Architecture

```mermaid
flowchart LR
    C["CircleCI"] -->|signed events| S["runsnext backend<br/>Hono · Neon · Vercel Queues"]
    V["Vercel"] -->|signed events| S
    S -->|APNs| I["iPhone / Mac<br/>SwiftUI (unchanged)"]
    S -->|FCM| A["Android<br/>Exact app"]
    A -->|"/v1 API<br/>Google ID token"| S
    I -->|"/v1 API<br/>Apple ID token"| S
    A --> W["Android home-screen widget<br/>last saved snapshot"]
```

```mermaid
flowchart TB
    subgraph android["android/ (Exact app)"]
        UI["app.contract<br/>screens in Contract"] --> DATA["app.ts<br/>data seam, TypeScript on Hermes"]
        DATA --> DOMAIN["domain/<br/>ported Swift policies"]
        DATA --> PKG["@exact/sign-in · @exact/push<br/>encrypted secrets · SQLite cache"]
    end
    DOMAIN -. tested against .-> FIX["contracts/examples/*.json"]
    DATA -->|fetch| API["backend /v1"]
```

## Decisions

| Decision | Choice | Why |
| --- | --- | --- |
| UI framework | Exact (pre-1.0, built from a checkout) | The experiment. It ships Google sign-in, FCM push, encrypted secrets, SQLite and widgets for Android, so little custom Kotlin is needed. |
| Android sign-in | Google only, through `@exact/sign-in` (Credential Manager) | Apple sign-in is not available on Android in Exact, and we do not want it there. |
| Account linking | None for now: a Google account and an Apple account are separate runsnext accounts | Apple often hides the real email, so matching by email is unreliable. Revisit if needed. |
| Push | FCM, added next to APNs on the backend | The outbox and retry logic stays; only the sender differs. |
| Shared logic | Port the Swift policies to plain TypeScript in `android/domain/` | Swift packages cannot run in Exact. The JSON fixtures in `contracts/examples/` prove the port matches. |
| Exact checkout | `~/personal/exact`, pinned to one commit in `android/EXACT_COMMIT` | Exact changes daily; a pin keeps builds reproducible. |

## Phases

### 1. Backend: Google sign-in and FCM (`backend/`)

- Migration `010_google_fcm.sql`:
  - `accounts.apple_subject` becomes nullable; add `google_subject text UNIQUE`; check that exactly one subject is set.
  - Allow `environment = 'fcm'` on `devices` (and keep `live_activities` Apple-only).
  - A table for consumed Google tokens, like `consumed_apple_tokens`, to stop replays.
- `src/auth.ts`: `verifyGoogle(idToken, nonce)` against Google's JWKS (`https://www.googleapis.com/oauth2/v3/certs`), issuer `https://accounts.google.com`, audience `GOOGLE_WEB_CLIENT_ID`, nonce check. `login` takes the provider; Google accounts need no refresh token, and account deletion skips Apple revocation for them.
- `src/app.ts`: `POST /v1/auth/google`. The registration schema accepts `environment: 'fcm'` with an FCM token shape (FCM tokens are not hex).
- `src/fcm.ts`: send through the FCM HTTP v1 API with a service-account JWT. `api/queues/push.ts` picks APNs or FCM by `environment`.
- Update `openapi.yaml`, `contracts/examples/`, and tests together.

### 2. Exact toolchain and app skeleton (`android/`)

- Install Rust (rustup) and Bun 1.4.2 side by side, clone Exact, run `bun scripts/exact.mjs setup`.
- `exact new android`; build and run on the Android emulator with `bun exact.mjs android --run`.
- Skeleton screens: Sign in → Projects → Project detail → Build detail, Activity, Settings, with the demo fixtures from `contracts/examples/`.

### 3. Domain port (`android/domain/`)

Port from `Packages/RunsnextCore` and `Packages/RunsnextClient`, pure TypeScript, no Exact imports:

- wire types from `backend/openapi.yaml`;
- `BuildStatus`, `DeployEnvironment`, `ProductionBranchMatcher`, `RepositoryGrouper`, `RepoCard` merge (CircleCI + Vercel), deploy holds, `WatchlistPolicy`, `RunSpan`, `BuildDuration`, `ActivityDays`;
- `bun test` against `contracts/examples/*.json`.

### 4. Screens and data (Contract + `app.ts`)

- API client with session refresh; session tokens in Exact's encrypted secrets.
- Offline cache in SQLite with a "last updated" time, matching iOS.
- Actions: approve, reject, retry, cancel, deploy (with optional `env`), using idempotency keys like iOS.
- Per-project follow mode and notification preferences.

### 5. Android extras

- FCM registration and notification taps that open the matching run.
- Home-screen widget from the last saved snapshot.
- Instead of a Live Activity: an ongoing progress notification for a running build (later).

### 6. Measure

- Cold start (`adb shell am start -W`, Perfetto), scroll jank on a 500-run list (`dumpsys gfxinfo`), and time from action tap to updated status.
- Write the results in `docs/android/MEASUREMENTS.md`.

## Risks

- Exact is pre-1.0 and changes daily; a pinned commit may still need upgrades by hand.
- Exact's Android look is drawn on a canvas with Material 3 styling; parity and TalkBack checks are still in progress upstream.
- A first native build takes 10 to 15 minutes.
- The fork on GitHub (`adityaongit/runsnext`) still needs creating; the GitHub fork API returned HTTP 500 on 2026-12-10.

## Out of scope for now

- Apple sign-in on Android.
- Linking Apple and Google accounts.
- Replacing the iOS or Mac apps with Exact.
