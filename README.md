<div align="center">
  <img src="ios/BuildNotifier/Assets.xcassets/AppIcon.appiconset/AppIcon.png" width="112" height="112" alt="runsnext app icon">

  <h1>runsnext</h1>

  <p><strong>Your builds, right on your iPhone.</strong></p>
  <p>CircleCI builds and Vercel deployments, together on your iPhone.<br>See the branch that needs attention, open its latest run, and keep your release moving.</p>

  <p>
    <img src="https://img.shields.io/badge/iOS-26%2B-111111?style=flat-square&logo=apple&logoColor=white" alt="Requires iOS 26 or later">
    <img src="https://img.shields.io/badge/Built_with-SwiftUI-147EFB?style=flat-square&logo=swift&logoColor=white" alt="Built with SwiftUI">
    <img src="https://img.shields.io/badge/Status-Developer_preview-F59E0B?style=flat-square" alt="Developer preview">
    <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-22C55E?style=flat-square" alt="MIT license"></a>
  </p>

  <p>
    <a href="#try-the-preview"><strong>Try the preview</strong></a> ·
    <a href="docs/iphone-install.md">Install on iPhone</a> ·
    <a href="backend/README.md">Backend setup</a> ·
    <a href="docs/ios-release.md">Release checklist</a>
  </p>
</div>

## A clear view of every release

<table>
  <tr>
    <td align="center" width="33%"><a href="docs/images/dashboard.png"><img src="docs/images/dashboard.png" width="240" alt="Projects screen with watched project sections, latest branch runs, and status filters"></a><br><strong>Every project at a glance</strong></td>
    <td align="center" width="33%"><a href="docs/images/project-detail.png"><img src="docs/images/project-detail.png" width="240" alt="Project details with branch statuses and recent runs"></a><br><strong>Follow every branch</strong></td>
    <td align="center" width="33%"><a href="docs/images/build-detail.png"><img src="docs/images/build-detail.png" width="240" alt="Build details with status, duration, and a workflow awaiting approval"></a><br><strong>Keep the workflow moving</strong></td>
  </tr>
  <tr>
    <td align="center" width="33%"><a href="docs/images/activity.png"><img src="docs/images/activity.png" width="240" alt="Activity events grouped by day, showing project, branch, and build status"></a><br><strong>Know what changed</strong></td>
    <td align="center" width="33%"><a href="docs/images/settings.png"><img src="docs/images/settings.png" width="240" alt="Settings with provider connections, notification status, and appearance choices"></a><br><strong>Make it yours</strong></td>
    <td align="center" width="33%"><a href="docs/images/dark-dashboard.png"><img src="docs/images/dark-dashboard.png" width="240" alt="Projects screen with native grouped lists in dark mode"></a><br><strong>Ready for dark mode</strong></td>
  </tr>
</table>

<p align="center"><sub>Native app screenshots captured on iPhone 17 Pro Simulator running iOS 27.2, using illustrative demo fixtures. Live monitoring requires a configured backend and connected provider accounts.</sub></p>

## From pipeline to pocket

```mermaid
flowchart LR
    C["CircleCI<br/>Builds & workflows"] --> S["runsnext service<br/>Watch · Detect · Notify"]
    V["Vercel<br/>Deployments"] --> S
    S --> I["iPhone<br/>Projects · Branches · Activity"]
    S --> N["APNs<br/>Alerts & Live Activities"]
    S --> W["Widgets<br/>A glance at your projects"]
    classDef provider fill:#eff6ff,stroke:#3b82f6,color:#172554
    classDef service fill:#172554,stroke:#60a5fa,color:#ffffff
    classDef surface fill:#ecfdf5,stroke:#10b981,color:#064e3b
    class C,V provider
    class S service
    class I,N,W surface
```

Open **Projects** to see your watchlist and each branch’s latest run. Approvals and active builds appear first within each project. Open a project for all observed branches and recent runs, or jump straight into a branch’s latest workflow. **Activity** keeps recent changes together by day; **Settings** keeps connections, alerts, appearance, and account controls within reach.

Native lists, grouped forms, system colors, and familiar iPhone navigation keep the focus on your builds. Choose **System**, **Light**, or **Dark** in Settings.

Run the [local demo](#try-the-preview) to explore these screens, or follow the [screenshot guide](docs/screenshots.md) to capture the app on a simulator or your iPhone.

The [native polish review](docs/native-polish-review.md) records the readability, layout, feedback, and accessibility work, with repeatable long-text and empty-workspace scenarios.

## Less checking. More context.

| | What you can do |
| --- | --- |
| **Projects first** | See every watched project, including those awaiting their first sync. Search projects or branches, then filter for running builds, failures, or approvals. Each project shows up to three branch summaries, with approvals and active runs first. |
| **A path from alert to action** | Inspect workflow jobs, commits, authors, and durations. Approve, retry, cancel, or trigger a CircleCI branch deployment with a confirmation before each action. |
| **Clear alert setup** | See iOS notification permission and runsnext device registration separately. Choose alerts for failures, successes, and approvals, with optional build-start alerts. Notification taps open the relevant build. |
| **A glance from Home or Lock Screen** | Home Screen widgets show watched-project summaries. Start a Live Activity from a running build to follow its progress on the Lock Screen. |
| **Context when offline** | Read saved summaries and build details with an explicit last-updated time. Refresh your connection before taking an action. |
| **A guided first run** | Sign in with Apple, connect a provider, choose projects, then enable notifications or leave them for later. Setup resumes if you step away. |
| **Native from the first tap** | Independent Projects, Activity, and Settings navigation, native glass controls, accessible status labels, and a choice of System, Light, or Dark appearance. |

Monitoring checks approximately once a minute; alerts may take longer to arrive. The app reports permission and registration without claiming that an individual alert was delivered. iOS controls notification presentation and widget refresh. Widgets and Live Activities are implemented; their release validation is tracked in the [device checklist](docs/ios-release.md).

## Connect the tools you already use

| Provider | Connect with | Available in the app |
| --- | --- | --- |
| **CircleCI** | Personal API token | Monitor workflows and jobs; approve, retry, cancel, and deploy a branch with an optional `env` parameter. |
| **Vercel** | Personal API token; browser authorization appears only when the integration is configured | Monitor deployments and open the provider dashboard for further actions. |

CircleCI project discovery currently supports followed projects through the legacy GitHub/Bitbucket API, matching the Mac app. See the [backend guide](backend/README.md#account-and-credentials) for connection details and limits.

Once the service is configured:

1. **Sign in with Apple**, then connect CircleCI or Vercel using the service-specific token instructions.
2. **Choose your projects** in the searchable watchlist. The preview defaults to ten watched projects per account.
3. **Set up notifications** now or later. Settings shows provider connection health and flags accounts that need reconnecting.
4. **Follow your releases** from Projects, Activity, widgets, or a running build’s Live Activity.

The backend monitors projects while the app is closed and sends updates through APNs. Provider credentials are encrypted on the server; account sessions live in the iPhone Keychain, and widgets use a separate, read-only credential.

## Try the preview

**This is a developer preview in a private repository.** The fntune backend is deployed with Apple sign-in and separate Sandbox and Production APNs credentials. Physical-iPhone testing verified sign-in, registration, and real CircleCI builds. An internal TestFlight notification was also confirmed on the iPhone and opened the matching run details. Each verification is a point-in-time check; APNs acceptance alone does not establish delivery.

Invitation-only internal TestFlight is available; a public beta is not available yet. The [internal TestFlight guide](docs/testflight.md) covers installation, automatic updates, and uploading future builds without connecting an iPhone. Repository access is required for the source checkout below. Run the native interface locally with demo data, or configure your own backend.

With **Xcode 26+**, an **iOS 26+ Simulator**, and **XcodeGen** installed:

```sh
git clone https://github.com/fntune/build-notifier-ios.git
cd build-notifier-ios
./scripts/generate-ios-project.sh
open ios/BuildNotifier.xcodeproj
```

In Xcode, choose the **BuildNotifier** scheme and an iPhone simulator. Under **Product → Scheme → Edit Scheme → Run → Arguments**, add `--demo` to the launch arguments, then run. Demo mode uses illustrative fixtures, requires no account or backend, and cannot perform provider actions. It is available only in Debug builds.

To run on your own device, follow [Install on iPhone](docs/iphone-install.md). For a connected app, follow [iOS configuration](ios/README.md#open-and-configure) and [backend provisioning](backend/README.md#provisioning-and-release). Apple sign-in, APNs, and distribution require your Apple Developer registrations and service credentials. The [release checklist](docs/ios-release.md) covers the physical-device checks before TestFlight.

## Built to be worked on

The repository contains the iPhone app, its widget extension, and the service that powers monitoring. Shared Swift models and grouping logic come from Build Notifier for macOS.

See the [architecture and ownership map](docs/architecture.md) for where to make a change, and the [refactor decision log](docs/untangle-decisions.md) for the structural decisions and verification evidence.

<details>
<summary><strong>Architecture and repository map</strong></summary>

| Path | Purpose |
| --- | --- |
| `ios/` | SwiftUI iPhone app, WidgetKit extension, ActivityKit integration, and client tests |
| `backend/` | TypeScript/Hono API, Neon PostgreSQL migrations, Vercel Queues, scheduled polling, and APNs |
| `Packages/BuildNotifierCore/` | Portable Swift provider models, statuses, and repository grouping |
| `contracts/examples/` | JSON fixtures shared by backend and client tests |
| `docs/ios-release.md` | Signing, service setup, and device-validation checklist |

`ios/project.yml` and the checked-in configuration files are the Xcode project's source of truth. Generate the project with `./scripts/generate-ios-project.sh`; the generated project is ignored.

The app reads a versioned `/v1` API. Scheduled workers poll watched projects, persist status changes, and queue push delivery. Provider actions run on the backend with account checks and idempotency keys. See the [API contract](backend/openapi.yaml) and [backend guide](backend/README.md) for operational details.

</details>

<details>
<summary><strong>Run local checks</strong></summary>

Use a Mac with Xcode 26+, XcodeGen, and Node.js 22.19+.

```sh
swift test --package-path Packages/BuildNotifierCore
swift test --package-path ios
npm --prefix backend ci
npm --prefix backend run check
npm --prefix backend test
./scripts/generate-ios-project.sh
xcodebuild build-for-testing \
  -project ios/BuildNotifier.xcodeproj \
  -scheme BuildNotifier \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath build/ios \
  CODE_SIGNING_ALLOWED=NO
```

Backend tests use embedded PostgreSQL and stub external service boundaries. Local tests and compilation do not establish that Apple sign-in, provider permissions, queues, or APNs work against live services. See the [iOS guide](ios/README.md#build-and-test) for Simulator tests and the [release checklist](docs/ios-release.md) for device validation.

</details>

<details>
<summary><strong>Current boundaries</strong></summary>

- Monitoring covers recent activity rather than importing a full build history; polling windows and rate limits are documented in the [backend guide](backend/README.md#monitoring-and-actions).
- Vercel deployments are read-only in the app. Build actions are available for CircleCI.
- Automatic approvals, native log streaming, dedicated iPad layouts, billing, and Mac account synchronization are deferred.
- Activity history is retained for 30 days by default. Apple controls notification delivery and widget scheduling.

</details>

## Origin and license

Built by [fntune](https://github.com/fntune). Shared Swift models, grouping behavior, and app artwork derive from [Build Notifier for macOS](https://github.com/anuj-delta/build-notifier-mac), commit `1310489`. The iOS app is developed in this separate repository.

Released under the [MIT License](LICENSE), with the original MIT notice retained.
