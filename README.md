<div align="center">
  <img src="ios/BuildNotifier/Assets.xcassets/AppIcon.appiconset/AppIcon.png" width="112" height="112" alt="runsnext app icon">

  <h1>runsnext</h1>

  <p><strong>Keep your builds within reach.</strong></p>
  <p>CircleCI builds and Vercel deployments, together on your iPhone.<br>See what is running, find what failed, and keep a release moving.</p>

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
    <td align="center" width="25%"><a href="docs/images/dashboard.png"><img src="docs/images/dashboard.png" width="220" alt="Builds dashboard showing running builds, failures, approvals, and repository activity"></a><br><strong>Your builds, together</strong></td>
    <td align="center" width="25%"><a href="docs/images/build-detail.png"><img src="docs/images/build-detail.png" width="220" alt="CircleCI build detail showing branch, status, commit, duration, and workflow jobs awaiting approval"></a><br><strong>The details that matter</strong></td>
    <td align="center" width="25%"><a href="docs/images/activity.png"><img src="docs/images/activity.png" width="220" alt="Activity feed showing recent status changes across watched projects"></a><br><strong>Know what changed</strong></td>
    <td align="center" width="25%"><a href="docs/images/dark-dashboard.png"><img src="docs/images/dark-dashboard.png" width="220" alt="Builds dashboard in dark mode"></a><br><strong>At home on iPhone</strong></td>
  </tr>
</table>

<p align="center"><sub>Native app screenshots captured on iPhone 17 Pro Max running iOS 26.6.2, using illustrative demo fixtures. Live monitoring requires a configured backend and connected provider accounts.</sub></p>

## From pipeline to pocket

```mermaid
flowchart LR
    C["CircleCI<br/>Builds & workflows"] --> S["runsnext service<br/>Watch · Detect · Notify"]
    V["Vercel<br/>Deployments"] --> S
    S --> I["iPhone<br/>Builds · Details · Activity"]
    S --> N["APNs<br/>Alerts & Live Activities"]
    S --> W["Widgets<br/>A glance at your projects"]
    classDef provider fill:#eff6ff,stroke:#3b82f6,color:#172554
    classDef service fill:#172554,stroke:#60a5fa,color:#ffffff
    classDef surface fill:#ecfdf5,stroke:#10b981,color:#064e3b
    class C,V provider
    class S service
    class I,N,W surface
```

See every watched repository, open the workflow that needs attention, and follow recent changes in Activity. Light and dark appearances use native SwiftUI surfaces.

Run the [local demo](#try-the-preview) to explore these screens, or follow the [screenshot guide](docs/screenshots.md) to capture the app on a simulator or your iPhone.

## Less checking. More context.

| | What you can do |
| --- | --- |
| **One place to check** | See CircleCI builds and Vercel deployments grouped by repository. Search by repository or branch, then filter for running builds, failures, or approvals. |
| **A path from alert to action** | Inspect workflow jobs, commits, authors, and durations. Approve, retry, cancel, or trigger a CircleCI branch deployment with a confirmation before each action. |
| **Updates beyond the app** | Choose alerts for failures, successes, and approvals, with optional build-start alerts. Notification taps take you to the relevant build. |
| **A glance from Home or Lock Screen** | Home Screen widgets show watched-project summaries. Start a Live Activity from a running build to follow its progress on the Lock Screen. |
| **Context when offline** | Read saved summaries and build details with an explicit last-updated time. Refresh your connection before taking an action. |
| **Native from the first tap** | SwiftUI navigation, Liquid Glass controls, system light and dark appearances, and familiar iPhone tabs and sheets. |

Push notifications, widgets, and Live Activities have implementation support; live delivery still needs service configuration and signed-device validation. Monitoring runs approximately once a minute when configured. iOS controls widget refresh and notification delivery.

## Connect the tools you already use

| Provider | Connect with | Available in the app |
| --- | --- | --- |
| **CircleCI** | Personal API token | Monitor workflows and jobs; approve, retry, cancel, and deploy a branch with an optional `env` parameter. |
| **Vercel** | Browser integration authorization or personal token | Monitor deployments and open the provider dashboard for further actions. |

CircleCI project discovery currently supports followed projects through the legacy GitHub/Bitbucket API, matching the Mac app. See the [backend guide](backend/README.md#account-and-credentials) for connection details and limits.

Once the service is configured:

1. **Sign in with Apple** and connect your providers.
2. **Choose the projects to watch** and the alerts you want. The beta defaults to ten watched projects per account.
3. **Follow your releases** from Builds, Activity, widgets, or a running build's Live Activity.

The backend monitors projects while the app is closed and sends updates through APNs. Provider credentials are encrypted on the server; account sessions live in the iPhone Keychain, and widgets use a separate, read-only credential.

## Try the preview

**This is a developer preview.** The fntune backend is deployed, with Apple sign-in and Sandbox APNs configured. Apple sign-in and a test notification through the deployed queue to APNs have been verified with a physical iPhone. CircleCI monitoring has also been verified with five watched projects and 12 real builds displayed on the iPhone. An alert from a new build status change has not yet been observed. A public TestFlight build is not available yet. You can run the native interface locally with demo data or configure your own backend.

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
