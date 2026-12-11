<div align="center">
  <img src="ios/Runsnext/Assets.xcassets/AppIcon.appiconset/AppIcon.png" width="112" height="112" alt="runsnext app icon">

  <h1>runsnext</h1>

  <p><strong>Your builds on Android and iPhone, from one app.</strong></p>
  <p>Follow CircleCI builds and Vercel deployments in one workspace.<br>See the branch that needs attention and act on it.</p>

  <p>
    <img src="https://img.shields.io/badge/Android-Material_3-3DDC84?style=flat-square&logo=android&logoColor=white" alt="Android, Material 3">
    <img src="https://img.shields.io/badge/iOS-UIKit-111111?style=flat-square&logo=apple&logoColor=white" alt="iOS, UIKit">
    <img src="https://img.shields.io/badge/Built_with-Exact-4630EB?style=flat-square&logo=expo&logoColor=white" alt="Built with Exact">
    <img src="https://img.shields.io/badge/Status-Experiment-F59E0B?style=flat-square" alt="Experiment">
    <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-22C55E?style=flat-square" alt="MIT license"></a>
  </p>

  <p>
    <a href="#run-the-app"><strong>Run the app</strong></a> ·
    <a href="docs/exact/PLAN.md">Plan</a> ·
    <a href="docs/exact/ANDROID-DESIGN.md">Android design</a> ·
    <a href="backend/README.md">Backend setup</a>
  </p>
</div>

This is a fork of [sour4bh/runsnext](https://github.com/sour4bh/runsnext) that rewrites the app with [Exact](https://github.com/expo/exact), Expo's Rust-based app framework. One source (`app/`) builds a native Android app and a native iOS app. Each platform keeps its own look: Material 3 on Android, the original runsnext SwiftUI design on iOS.

> **Status.** Android runs on the emulator with demo data. Live data, Google sign-in and FCM push are wired in the backend but not yet in the app. iOS builds with Xcode 27 (Swift 6.4, iOS 27.1+ SDK) and runs on the simulator with demo data. See the [plan](docs/exact/PLAN.md) for phases.

## Android

<table>
  <tr>
    <td align="center" width="33%"><a href="docs/images/android/projects-light.png"><img src="docs/images/android/projects-light.png" width="240" alt="Projects with runs that need you, search and filter chips"></a><br><strong>What needs you, first</strong></td>
    <td align="center" width="33%"><a href="docs/images/android/run-hold-light.png"><img src="docs/images/android/run-hold-light.png" width="240" alt="Run details waiting for approval, with Reject and Deploy to sigma"></a><br><strong>Approve from the run</strong></td>
    <td align="center" width="33%"><a href="docs/images/android/projects-scrolled-dark.png"><img src="docs/images/android/projects-scrolled-dark.png" width="240" alt="Repository with its branches as segmented tiles, dark theme"></a><br><strong>Every branch at a glance</strong></td>
  </tr>
  <tr>
    <td align="center" width="33%"><a href="docs/images/android/run-failed-dark.png"><img src="docs/images/android/run-failed-dark.png" width="240" alt="A failed run with Retry, dark theme"></a><br><strong>Retry a failed build</strong></td>
    <td align="center" width="33%"><a href="docs/images/android/activity-dark.png"><img src="docs/images/android/activity-dark.png" width="240" alt="Activity grouped by day, dark theme"></a><br><strong>Know what changed</strong></td>
    <td align="center" width="33%"><a href="docs/images/android/settings-light.png"><img src="docs/images/android/settings-light.png" width="240" alt="Settings with connections, notification switches and follow mode"></a><br><strong>Make it yours</strong></td>
  </tr>
</table>

<p align="center"><sub>Captured on the Android emulator (API 35) with the demo workspace in <code>app/fixtures/demo-workspace.json</code>.</sub></p>

Deploy, Approve and Reject ask first in a Material dialog ([screenshot](docs/images/android/run-confirm-light.png)); Retry acts on one tap.

The Android design follows Google's own apps: a large top app bar that collapses on scroll, segmented lists, status cards with button groups, the flexible navigation bar and Material Symbols. The reasoning and the Exact limits it works around are in [ANDROID-DESIGN.md](docs/exact/ANDROID-DESIGN.md).

## How it fits together

```mermaid
flowchart LR
    C["CircleCI"] -->|signed events| S["runsnext backend<br/>Hono · Neon · Vercel Queues"]
    V["Vercel"] -->|signed events| S
    S -->|FCM| A["Android<br/>Exact app"]
    S -->|APNs| I["iOS<br/>Exact app"]
    A -->|"/v1 API, Google sign-in"| S
    I -->|"/v1 API, Apple sign-in"| S
```

| Path | Purpose |
| --- | --- |
| `app/app.contract` | Screens, written in Exact's Contract language. Android and iOS branch where their native patterns differ. |
| `app/material.contract`, `app/app.forma` | Material 3 building blocks, status colors and icons |
| `app/app.ts` | Data module (TypeScript on Hermes): demo workspace now, the `/v1` API next |
| `app/domain/` | Plain TypeScript port of the Swift `RunsnextCore` and `RunsnextClient` policies, with 89 tests |
| `app/app.test.contract` | UI tests that run on Android and the web |
| `backend/` | TypeScript/Hono API. Adds Google sign-in (`POST /v1/auth/google`) and FCM push next to Apple and APNs. |

Android signs in with Google only, iOS with Apple only. The two kinds of account are not linked.

## Run the app

You need Rust, Bun 1.4.2+, a checkout of [Exact](https://github.com/expo/exact) at the commit in `app/EXACT_COMMIT`, and the Android SDK with an emulator. [EXACT-NOTES.md](docs/exact/EXACT-NOTES.md) has the full setup.

```sh
cd app
bun exact.mjs --help              # first run creates .exact/checkout
bun exact.mjs dev --android       # build, run, and reload on save
bun exact.mjs test android        # UI tests on the emulator
bun exact.mjs test web
bun exact.mjs verify android      # layout and accessibility checks
(cd domain && bun test)
```

Backend checks:

```sh
npm --prefix backend ci
npm --prefix backend run check
npm --prefix backend test
```

## The original SwiftUI apps

[Sourabh's runsnext](https://github.com/sour4bh/runsnext) ships a SwiftUI iPhone app (widgets, Live Activities) and a Mac menu-bar app. They stay in `ios/`, `macos/` and `Packages/` until the Exact app matches them, and this fork merges upstream changes regularly.

<table>
  <tr>
    <td align="center" width="33%"><a href="docs/images/dashboard.png"><img src="docs/images/dashboard.png" width="200" alt="SwiftUI Projects screen"></a><br><sub>Projects</sub></td>
    <td align="center" width="33%"><a href="docs/images/build-detail.png"><img src="docs/images/build-detail.png" width="200" alt="SwiftUI build details"></a><br><sub>Build details</sub></td>
    <td align="center" width="33%"><a href="docs/images/settings.png"><img src="docs/images/settings.png" width="200" alt="SwiftUI Settings"></a><br><sub>Settings</sub></td>
  </tr>
</table>

To build them you need Xcode 26+ and XcodeGen: run `./scripts/generate-ios-project.sh`, open `ios/Runsnext.xcodeproj` and choose **RunsnextiOS** (add `--demo` for demo data) or **RunsnextMac**. The [architecture map](docs/architecture.md), [iOS release checklist](docs/ios-release.md), [TestFlight guide](docs/testflight.md) and [monitoring guide](docs/monitoring.md) cover them.

## Credits

The product, backend and SwiftUI apps are [Sourabh's runsnext](https://github.com/sour4bh/runsnext), built by [fntune](https://github.com/fntune) as a fork of [Build Notifier](https://github.com/anuj-delta/build-notifier-mac), the Mac menu-bar app runsnext grew from. This fork adds the Exact app, Google sign-in and FCM. Released under the [MIT License](LICENSE).
