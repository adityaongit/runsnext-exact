# Exact notes for the Android app

Notes from setting up Exact for `android/` (phase 2 of [PLAN.md](PLAN.md)). Paths in backticks without `android/` are in the Exact checkout at `~/personal/exact`, pinned in `android/EXACT_COMMIT` (`5d4b9ec05d7fbb16f5a029b4a5f1881497a05c8d`, 2026-12-10). Exact changes daily: check these against the pinned commit before relying on them.

## Toolchain and commands

| Tool | Where | Version |
| --- | --- | --- |
| rustup / Rust | `~/.cargo/bin` (no shell profile change) | rustup 1.29.3, Rust 1.100.1 (pinned by `rust-toolchain.toml`) and nightly-2026-08-21 for web |
| Bun for Exact | `~/.bun-1.4.2/bin/bun` (the default `~/.bun` stays 1.3.11) | 1.4.2 |
| Android SDK platform | `$ANDROID_HOME/platforms/android-37.2` (installed with `sdkmanager`) | 37.2 |
| Hermes for Android | `~/.cargo/hermes-lean-sys/hermes-vanilla-d412d3bd8512-v7/` | installed by `setup` |

Every command below runs with this environment:

```sh
export PATH=$HOME/.bun-1.4.2/bin:$HOME/.cargo/bin:$PATH
export ANDROID_HOME=$HOME/Library/Android/sdk
export JAVA_HOME=/Library/Java/JavaVirtualMachines/jdk-21.jdk/Contents/Home
export ANDROID_SERIAL=emulator-5554   # required when more than one device is attached
```

```mermaid
flowchart LR
    A["exact.mjs setup<br/>13.5 min, once"] --> B["exact new<br/>scaffold"]
    B --> C["android --run<br/>first: 7.5 min<br/>later: 15-25 s"]
    C --> D["test android<br/>about 30 s"]
    C --> E["agent android<br/>screenshot / tap"]
    D --> F["verify android"]
```

| Step | Command (from `android/` unless noted) | Observed time |
| --- | --- | --- |
| One-time setup | `bun scripts/exact.mjs setup` (in `~/personal/exact`) | 808 s (13.5 min) |
| Check Android prerequisites | `bun scripts/exact.mjs setup --check --platform android` | a few seconds |
| Scaffold | `bun ~/personal/exact/scripts/exact.mjs new <dir> --name runsnext --bundle-id dev.adityaongit.runsnext --with android` | under 5 s |
| Type-check Contract and `app.ts` | `bun exact.mjs contract build app.contract` (`--json --errors-only` for CI) | a few seconds |
| First Android build, install and launch | `bun exact.mjs android --run` | 442 s build, 4.5 s install |
| Later builds after a Contract or TS edit | `bun exact.mjs android --run` | 15 to 18 s build, under 1 s install |
| Tests on the emulator | `bun exact.mjs test android` (drives the APK installed by `android`; it does not build) | 29 s for 5 tests |
| Tests on the web | `bun exact.mjs test web` (builds its own copy) | 15 s for 5 tests |
| Screenshot or drive by hand | `bun exact.mjs agent android --reset-storage "tap google-sign-in" "clock data" "screenshot $PWD/.screens/x.png"` | a few seconds |
| Full check | `bun exact.mjs verify android` (builds, runs every `*.test.contract`, checks screens in light and dark, at the largest text size, and after a relaunch) | 196 s the first time, about 100 s of checking after that |
| Live reload while editing | `bun exact.mjs dev --android` | not tried yet |

Notes:
- `test android` and `agent android` do not rebuild. Run `bun exact.mjs android` after every Contract edit, or the driver refuses to drive a stale build.
- The build output goes to `android/target/` (gitignored by the scaffold). Native shells go to `android/.exact/shells/`, also gitignored.
- The APK is `android/target/android/app/outputs/apk/release/app-release.apk`. It is signed with a debug key unless the `EXACT_KEYSTORE*` variables are set (`docs/recipes/mobile-build.md`).

## Setup errors and fixes

1. `setup` ended with `needed  Android SDK platform: missing (SDK 37.2)`. Fix: `$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager --sdk_root=$ANDROID_HOME 'platforms;android-37.2'`. No sudo needed.
2. `setup` also reports Xcode 26.6 and iOS SDK 26.5 as too old (Exact needs Xcode with Swift 6.4+ and iOS SDK 27.1). That only blocks iOS and macOS builds, not Android.
3. `contract build` errors and warnings hit while writing the skeleton:
   - `lower-root-region`: a view's root cannot be an `if`. Put the `if` inside `main`.
   - `lower-tablist-conditional`: the tab bar must stay in the tree. Hide it with `display=(signedIn ? "flex" : "none")` instead of putting it under an `if`.
   - `lower-grouped-list`: a section's `footer` must be its last line and not sit under an `if`.
   - The hidden tab panel's `header` still projected "Projects" into the Android top app bar over the sign-in screen. The fix was to put the header under `if signedIn`.
4. `verify android` (all 5 tests pass) first reported 20 findings:
   - A Projects section header link had a 24 dp tap target. Fixed with `min-height=48 display="flex"`.
   - 1 `contrast` finding said the filled "Continue with Google" label is 1.4:1 in dark mode. The app leaves the accent unsaid, and the finding did not come back on the second run.
   - 14 to 18 `card` findings said each `listStyle="inset-grouped"` section's fill equals the page background, in both light and dark. The app sets no fill, so this looks like Exact's Android grouped-list drawing (Material 3 polish is listed as in progress). They are left open and not accepted. A local note is in `.exact/diary/`. If they are on purpose, `app.json`'s `verify.accept` can take them.
5. `app.ts` failed the type check when a union of JSON-import types was spread together. The fix was a loose local `RawBuild` type. The data module must answer exactly the declared shape, so every optional wire field needs a default and extra fields (`approvalRequestId`, `url`) must be dropped.

## App manifest (`android/app.json`)

- Schema: `scripts/app.schema.json` (the app references it as `.exact/checkout/scripts/app.schema.json`).
- `app.id` and `app.name` are required. Set both before the first build: a later id change makes the next build cold and leaves the old app installed.
- The Android package is `host.android.id`, which defaults to `app.id` with `-` replaced by `_`. There is no `applicationId` key. The app installs as `dev.adityaongit.runsnext`.
- Other `host.android` keys: `minimumOS` (default 12), `notificationChannels`, `certificates` (for `assetlinks.json`), `permissions`, `locales`, `iconBackgroundColor`, `launchImage`, `webCredentials`.

## Sign-in with Google (`@exact/sign-in`)

Files: `packages/sign-in/README.md`, `packages/sign-in/exact.json`, `docs/recipes/sign-in.md`, `docs/contract-for-agents.md` ("native sign-in"). The reference app is `apps/auth-fixture/` (`app.ts`, `app.contract`, `sign-in.mjs` server).

- **Grant:** `auth.google <web-client-id>` (for example `'auth.google 1234-abc.apps.googleusercontent.com'`), plus `net.fetch <backend origin>`. On Android the ID token's `aud` is the **web** client ID. Google on Apple hosts uses the iOS client, so iOS-style grants list both.
- **Google Cloud:** you need a web client ID plus an Android OAuth client in the same project, with package `dev.adityaongit.runsnext` and the signing certificate. The docs only say "signing certificate". For Credential Manager it is in practice the SHA-1 of the debug or release key.
- **Android backing:** Credential Manager. It needs Google Play services on the device or emulator, so use a `google_apis` or Play image.
- **Contract:** draw the provider's own button and do not draw our own:

  ```contract
  use getIdentityCapabilities, IdentityCapabilities from "@exact/sign-in"
  resource ids = getIdentityCapabilities() as shape IdentityCapabilities
  if ids.providers.google.active
    exact-sign-in-button provider="google" press=googleSignIn testId="google-sign-in"
  ```

  The skeleton uses a plain `button` until this is wired up.
- **`app.ts`:** fetch a nonce from the backend when the screen shows. At the press, call `get` with nothing awaited before it:

  ```ts
  const credential = await credentials.get({ identity: { mode: 'active', providers: [{
    configURL: 'https://accounts.google.com/gsi/fedcm.json',
    clientId: '<web-client>.apps.googleusercontent.com', params: { nonce } }] } });
  const { handle, ...posted } = credential;  // POST `posted` (token = Google ID token JWT); never send `handle`
  ```

  Android-only options are `android: { filterByAuthorizedAccounts, autoSelectEnabled }`. A cancel or no account gives `NetworkError`, `NotAllowedError` or `AbortError`: show nothing for those.
- **Sign-out:** `preventSilentAccess()`.
- **Backend (phase 1):** verify against Google JWKS with `aud` set to the web client ID, check `iss`, `exp` and the single-use nonce.

## Push with FCM (`@exact/push`)

Files: `docs/recipes/push.md`, `docs/reference.md` (push section and "Android Expo push example"), `packages/push/exact.json`, `packages/push/expo.d.ts`.

- **Install:** `bun exact.mjs add push` (and `bun exact.mjs add notifications` for local notifications).
- **Firebase config:** `google-services.json` from the Firebase console goes beside `app.json`. Its client `package_name` must be `dev.adityaongit.runsnext`. To keep it elsewhere, set `"packages": {"@exact/push": {"android": {"googleServices": "<path>"}}}` in `app.json`.
  - Exact reads the file itself; the Google Services Gradle plugin is not used.
  - A release build without the file is refused (`push-google-services-missing`).
  - The first build after adding the package needs `bun exact.mjs android --write-locks`.
  - Do not commit the file if the repo is public. Its keys are not secret, but they are project-identifying.
- **Grants:** `device.push`, and `device.notifications purpose.notifications` to post notifications.
- **Token:** `use subscribePush, pushSubscription, PushSubscription, push, PushEvent from "@exact/push"`.
  - `subscribePush()` (called from a press) answers `PushSubscription` with `android: { installationId, token, appId }`. `token` is the FCM registration token to register with the backend as `environment: 'fcm'`.
  - `pushSubscription()` is a live resource that follows token rotation.
- **Channels:** `host.android.notificationChannels: [{ id, name, importance, sound }]`.
- **Taps:** put `"navigate": "/build/<id>"` in the FCM message `data`. A tap opens that route whether the app is warm or cold, with no app code.
  - A data-only message raises `push` on the root view (`main push=received`, payload `PushEvent = { data: string }`). It runs headless with a 10 s budget.
  - `"quiet_push_when_shown": true` suppresses the notification when its target is already on screen.

## Encrypted secrets

Files: `docs/reference.md` (secrets section), `docs/contract-for-agents.md` (secrets), `docs/recipes/files-and-grants.md`.

- **Grant:** one line per name, `secret.keep session.token`. A policy can follow the name, for example `secret.keep session.token user-presence`.
- **API:** the third argument of `answer`, `store`:
  - `store.set(name, value)`, `store.get(name)` (a string or `null`), `store.has(name)`, `store.forget(name)` and `store.locked`.
  - Reads are synchronous because secrets are loaded before boot.
- **Android backing:** AES-GCM files with keys wrapped by Android Keystore (not EncryptedSharedPreferences). Apple uses the Keychain, and the web uses `localStorage`.

## SQLite

Files: `docs/recipes/files-and-grants.md` (full example), `docs/reference.md` (SQLite section), `docs/patterns/list-detail/` (a tested app using SQLite).

```ts
const DB = 'app:/data/cache.db';
export const grants = `sqlite.open ${DB}`;   // roots: app:/data, app:/cache, app:/tmp
const db = await storage.sqlite.open(DB);    // storage = answer's 4th argument
await db.execute('CREATE TABLE IF NOT EXISTS snapshot (id INTEGER PRIMARY KEY, json TEXT NOT NULL, at TEXT NOT NULL)');
await db.execute('INSERT INTO snapshot (json, at) VALUES (?, ?)', [json, at]);
const rows = (await db.query('SELECT json, at FROM snapshot ORDER BY id DESC LIMIT 1')).rows; // arrays; INTEGER is bigint
await db.close();
```

Plain files use `storage.fs` with the grants `fs.read app:/data/x.json` and `fs.write app:/data/x.json`.

## fetch grants and the API origin

Files: `docs/recipes/rest-backend.md`, `docs/recipes/fetch-loading-error.md`, `docs/recipes/app-json.md`.

- **Grants:** newline-separated origins, for example `'net.fetch https://api.runsnext.dev'`. `net.fetch https:` allows any host. WebSockets use `net.websocket wss://…`.
- **API origin:** declare `"env": ["API_BASE_URL"]` in `app.json`. Read it as `const API = import.meta.env.API_BASE_URL` in a top-level const of `app.ts`.
  - The value comes from the environment, then `.env.local`, then `.env`. It is inlined at build time, so it must never hold a secret.
  - Per-build overrides use `"variants": {"dev": {"idSuffix": ".dev", "env": {...}}}` and `--variant`.
- **Data module rules:**
  - `Date.now`, `setInterval` and randomness are refused in `app.ts`; time comes in as an argument.
  - A failed read should throw, so Exact keeps the previous answer.
  - `console.log` lands in the device log, even in release builds: never log tokens.

## Home-screen widgets on Android

Files: `docs/reference.md` (widgets, including the Android section), `apps/caltrain/app.json` (`widgets`), `apps/caltrain/widget.contract`.

- **Declaration:** a top-level `widgets` array in `app.json`, for example:

  ```json
  {"kind": "last-runs", "families": ["systemSmall", "systemMedium"], "component": "LastRuns",
   "props": "LastRunsProps", "refresh": "lastRuns", "preview": {"runs": []}}
  ```

  The component and its props shape live in a `.contract` file (for example `widget.contract`) that `app.contract` imports.
- **Data:** `refresh` names an `app.ts` source. It takes epoch ms and returns a timeline `[{ date, props }]`. The app asks its widgets to refresh each time it leaves the foreground.
- **Android 12+ behaviour:** `system*` families are home-screen widgets. A tap follows the entry's `link`, otherwise it opens the app. Gradients, images, styled borders and letter spacing fail the render.
- **Open question:** the documented refresh limits (no SQLite, 900 ms deadline, mirror data to JSON) are written for iOS. The docs do not say whether they apply on Android, so plan to mirror the last snapshot to a JSON file.
- `@exact/widgets` only has `placedWidgets()`, which is iOS and macOS only.

## Tests

Files: `docs/start-here.md` (tests table), `docs/recipes/tests.md`, `docs/contract-grammar.md#authored-tests`, `host/android/README.md`.

- **Discovery:** `*.test.contract` files beside `app.json` (here `android/app.test.contract`). Each test starts from empty storage and drives by `testId`.
- **Steps:**
  - Actions: `tap`, `type`, `back`, `reload`.
  - Clock: `clock data` (lands replies) and `clock settle` (ends motion).
  - Assertions: `expect tree has|missing "<testId>"`, `expect text "<testId>" == "…"` and `expect state nav.tab == "activity"`.
  - Answering requests: `answer fetch …` for network replies and `answer source …` for data sources.
- **Running:**
  - `bun exact.mjs test android` uses the installed APK, so run `bun exact.mjs android` first. It forwards the app server's loopback port to the device.
  - `bun exact.mjs test web` builds its own copy.
  - `verify android` builds by itself and also checks where each test ends.
- **Unit tests:** `app.ts` can also be unit-tested with `bun test` (`docs/recipes/unit-tests.md`). That is the right place for `android/domain/`.

## Telemetry

Exact asks agents to log friction with `bun exact.mjs feedback note`. Notes stay in `.exact/`, and sending them to Expo is opt-in. `bun exact.mjs feedback never` or `EXACT_FEEDBACK=0` turns it off.
