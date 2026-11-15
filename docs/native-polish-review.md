# Native iPhone polish review

Scope: the runsnext iPhone app’s welcome/setup flow, Projects, project/run details, Activity, Settings, connections, notifications, account actions, and pipeline form. The implementation follows the repository’s `AGENTS.md`: native SwiftUI `List`, `Form`, navigation, tabs, and system colors on iOS 26+. The supported app orientation is portrait; this is not an iPad, macOS, or web review.

Emil design engineering guided the implementation: use platform controls, keep repeated interactions immediate, make busy states visible, and preserve readable content as text grows. UI/UX Pro Max’s SwiftUI and accessibility guidance informed adaptive layouts and feedback. Its web-oriented palette, font, and landing-page suggestions were excluded. The status transition is a short opacity change with a Reduce Motion branch. The table below combines Emil’s Before/After/Why format with the owning `better-interface` domains. **Fixed means implemented and checked within the verification scope below.**

## Domain coverage

| Domain | Owning skill | Evidence and applied changes | Status |
| --- | --- | --- | --- |
| Accessibility | `better-accessibility` | Status names, decorative icons, combined row elements, approval target labels, native controls, Dynamic Type layout branches | Applied; VoiceOver interaction not verified |
| Layout | `better-layout` | Dashboard hierarchy, project/run context, stacked detail metadata and workflow jobs, native project picker | Applied; 375-point native UI flows and screenshots checked |
| Writing | `better-writing` | Owning skill unavailable | **Not reviewed**; individual state labels changed only to correct behavior |
| Typography | `better-typography` | Native text styles, readable wrapping, explicit timestamps/durations, monospaced numeric fields | Applied; maximum accessibility text size checked |
| Colors | `better-colors` | Semantic foregrounds and status symbols instead of coloring entire status/error messages | Applied; sampled Light/Dark rendered pairs recorded below |
| UI | `better-ui` | Native list grouping, separator alignment, stable busy indicators, pending-action guards, loading and recovery states | Applied; three native UI flows passed |

## Fixed findings

Locations refer to the current source. Severity describes the original user impact, not remaining work. Related symptoms share one row; this is a nine-finding consolidated report.

| Severity | Domain | Location | Before | After | Why |
| --- | --- | --- | --- | --- | --- |
| HIGH | Accessibility | `ios/BuildNotifier/Features/Builds/UI/BuildComponents.swift:16` | During implementation, adaptive native rows inherited a label style that dropped status words. | `StatusLabel` explicitly uses `.labelStyle(.titleAndIcon)` and exposes one status accessibility label. | Status remains understandable as text as well as a symbol; source-level adaptive layout alone did not ensure the rendered label stayed visible. |
| HIGH | Layout | `ios/BuildNotifier/Features/Builds/UI/DeployView.swift:29` | Project choices and confirmation identified targets by name; two CircleCI projects named Operations were ambiguous. | Native navigation picker shows project, repository, and connection; confirmation repeats that context. | The user can distinguish the target before requesting a pipeline. |
| HIGH | UI | `ios/BuildNotifier/Features/Settings/UI/SettingsView.swift:8`; `ios/BuildNotifier/Features/Notifications/Domain/NotificationState.swift:35` | Notification summary reflected iOS permission without accounting for failed device registration. | One delivery policy combines permission and registration, preserving failure, pending, quiet, and temporary states. | Permission alone does not establish that this iPhone is ready for build alerts. |
| HIGH | Colors | `ios/BuildNotifier/Features/Builds/UI/BuildComponents.swift:9`; `ios/BuildNotifier/Features/Connections/UI/ConnectionDetailView.swift:17`; `ios/BuildNotifier/Features/Notifications/UI/NotificationStatusContent.swift:12` | Whole status and error messages used green, orange, or red foregrounds on system surfaces. | Status/error text uses the primary foreground; semantic color stays on its icon. `UI/Color+Readability.swift` provides concrete adaptive secondary text; the existing accent asset has a darker Light variant. Native headers, footers, and metadata use explicit readable foregrounds. | Removes compounded footer dimming and improves sampled body/control pairs to at least 4.84:1. Status meaning is also expressed in words and symbols. |
| MEDIUM | Layout | `ios/BuildNotifier/Features/Builds/UI/BuildDetailView.swift:100`; `ios/BuildNotifier/Features/Builds/UI/BuildDetailView.swift:160`; `ios/BuildNotifier/Features/Builds/UI/BuildRows.swift:15` | Workflow names, status, duration, and metadata competed for horizontal space; fitting children could compress rather than select the stacked layout. | Intrinsic-size horizontal candidates fall back to stacked content; accessibility text sizes use explicit vertical detail rows, and the full commit is selectable in details. | Long identifiers and larger text get a readable presentation without hiding the distinguishing part. |
| MEDIUM | Typography | `ios/BuildNotifier/Features/Builds/UI/BuildComponents.swift:75`; `ios/BuildNotifier/Features/Builds/UI/BuildRows.swift:37`; `ios/BuildNotifier/UI/FreshnessView.swift:21` | Runs without a start time lacked a useful timestamp; bare durations and assembled relative-time fragments were harder to interpret. | Rows say Started or Updated, duration values say Elapsed or Duration, and freshness uses a single formatted message with a just-now state. | Distinguishes chronology from elapsed time and keeps missing start dates meaningful. |
| MEDIUM | UI | `ios/BuildNotifier/Features/Projects/UI/ProjectWatchToggle.swift:14`; `ios/BuildNotifier/Features/Notifications/UI/NotificationSettingsView.swift:17`; `ios/BuildNotifier/Features/Connections/UI/ConnectionView.swift:66`; `ios/BuildNotifier/Features/Settings/UI/AccountSettingsView.swift:17` | Several asynchronous actions had weak progress feedback or relied only on disabling a control. | Stable spinner slots or explicit saving/action labels accompany pending guards; token and browser connection progress stay distinct. | Confirms that input was received and prevents repeated work while a request is pending. |
| MEDIUM | UI | `ios/BuildNotifier/Features/Setup/UI/SetupView.swift:111`; `ios/BuildNotifier/Features/Projects/UI/DashboardView.swift:78` | Setup could show No projects found during an active load; search/filter emptiness offered no direct reset. | Loading shows Finding your projects; no-match results offer Clear search and filters. | Separates waiting from an empty result and gives the user an immediate recovery action. |
| LOW | Layout | `ios/BuildNotifier/Features/Projects/UI/DashboardView.swift:19`; `ios/BuildNotifier/Features/Activity/UI/ActivityView.swift:18`; `ios/BuildNotifier/App/WelcomeView.swift:28` | Informational headers competed with data rows and spacing varied between related surfaces. | Transparent informational rows, compact native sections, aligned separators, and consistent spacing clarify grouping. | Improves scanning while retaining native list and form behavior. |

## Break-ui scenarios

All cases enter through the same fixture boundary used by normal demo mode. Client wire types encode no string caps for these display fields, so examples use plausible project, repository, branch, author, and workflow names rather than repeated-character overflow strings.

| Scenario | Fixture coverage |
| --- | --- |
| Demo | Original three projects and stable screenshot run IDs |
| Worst case | Five projects, four watched, three connections, four repositories, and 17 runs covering all 15 normalized status values; long project/repository/branch/author/job names; short names; diacritics, CJK, RTL and emoji text; missing optional metadata; old and long-running builds; reconnect state |
| Duplicate deploy targets | Two watched CircleCI Operations projects on separate repositories and connections, alongside a Vercel Operations project |
| Empty | No projects, connections, repositories, or activity; missing demo details return a local unavailable error |
| One | One watched project, connection, repository, run, and activity event to exercise singular counts |

Source inspection confirms that optional run metadata is omitted when absent, pending runs can display Awaiting start, native scrollable lists remain in use, and one-project counts have a singular label. Original demo IDs still support the existing project-detail and build-detail capture contract. Native tests also verified navigation, search recovery, fixture changes on a loaded detail screen, invalid-route reset, and same-name target selection without submitting a provider action.

Decisions: wrap identifying content and detail metadata, retain native scrolling and controls, and keep the fixture compact. A 1,000-row performance scenario was intentionally excluded from this polish pass; no large-list performance claim is made. Fixtures, routing aliases, and controls are compiled only under `DEBUG`, require demo mode, and do not enter Release/TestFlight builds or live-account sessions.

## Reproduce the fixtures

Pass these arguments to the installed Debug app:

```text
--demo --demo-data worst --demo-controls
--demo --demo-data worst --screenshot-screen build-detail --screenshot-appearance dark
--demo --demo-data empty --screenshot-screen dashboard --screenshot-appearance light
--demo --demo-data one --screenshot-screen project-detail --screenshot-appearance light
```

`--demo-data` accepts `demo` (also `normal`), `worst`, `empty`, or `one`. The segmented Demo / Worst case / Empty / One control appears only with `--demo-controls`; its selection persists only for subsequent explicit control sessions. Ordinary `--demo` starts with the original fixture, and an explicit `--demo-data` overrides a saved selection. Switching disables content animation, refreshes details from the selected fixture, and returns removed items to their list.

Existing capture screens are `dashboard`, `project-detail`, `build-detail`, `activity`, `settings`, and `onboarding`. Debug aliases also expose `manage-projects`, `connections`, `notifications`, `deploy`, `connect-circleci`, and `connect-vercel`. The latter detail/form aliases use a Debug presentation modifier without adding production navigation routes. Appearance accepts `light` or `dark` for that launch without changing the saved theme.

Harness ownership:

- `ios/BuildNotifier/App/DemoData.swift`: scenarios, consistent fixtures, and installation boundary.
- `ios/BuildNotifier/App/DemoControls.swift`: opt-in segmented control and extra screenshot sheets.
- `ios/BuildNotifier/App/PreviewSupport.swift`: shared preview scenarios.
- `ios/BuildNotifier/Services/Platform/AppConfiguration.swift`: Debug launch parsing and persisted harness selection.
- `ios/BuildNotifier/App/AppStore.swift`, `AppStore+Builds.swift`, and `RootView.swift`: small Debug-only state, detail, and modifier hooks. An unavailable fixture run never falls through to the network.

## Verification record

| Check | Result |
| --- | --- |
| `git diff --check` | Passed during implementation; repeat after final edits |
| `xcrun swiftc -frontend -parse -D DEBUG` on fixture/configuration sources | Passed; syntax evidence only |
| Notification regression mutation: temporarily swap registered/failed delivery branches, then run `swift test --package-path ios --filter NotificationStateTests` | Mutation exited 1: seven tests, ten assertion failures across four cases, including false readiness after registration failure. Source restored byte-for-byte with matching SHA-256; restored run exited 0 with seven tests and zero failures. |
| `swift test --package-path Packages/BuildNotifierCore`; `swift test --package-path ios` | Passed: 10 shared-core tests and 49 client tests. |
| Xcode `build-for-testing`, then `test-without-building` for the BuildNotifier scheme | Passed: 49 iOS unit tests and three native UI tests, zero failures/skips, iPhone SE (3rd generation), iOS 27.2 (24B8117), 375-point width and maximum accessibility text size. |
| `./scripts/release-testflight.sh --build-number 3 --archive-only` | Validated signed Release app/widget, matching version 0.1.0 (3), production backend/push configuration, and privacy manifests. |
| Native captures | Six individually inspected gallery images in `docs/images/`: iPhone 17 Pro Simulator, iOS 27.2, standard Large text, Light/Dark. Debug stress captures in `docs/images/qa/`: 375-point iPhone SE, maximum accessibility text size, Worst/Empty/One and duplicate deployment confirmation. Provenance in `docs/images/capture-info.txt`. |
| Rendered status labels after `.titleAndIcon` | Status words and compact row heights verified in all six gallery screens. Workflow status and full approval action remain visible/reachable in the native large-text flow. |
| VoiceOver navigation and announcements | **Not verified** |
| Reduce Motion interaction | **Not verified**; source contains the status-animation gate |
| Measured rendered contrast | Sampled glyph-interior pairs pass; exact method and ratios below. This is bounded screenshot evidence, not certification of every system dialog or material. |
| Physical-device delivery, Live Activities, real provider mutations, and account deletion | **Not verified by demo fixtures** |

**Approve for the inspected portrait iPhone scope.** No HIGH finding remains in that scope. Writing remains unreviewed because its owning skill is unavailable; VoiceOver and Reduce Motion interaction remain unverified. Portrait coverage does not establish landscape, iPad, or other-platform behavior.


## Contrast receipts

Source app commit: `60d59ad`. PNGs are sRGB. Measurements use an explicit sRGB `CGContext`, exact foreground/background bytes, and uniform 3×3 glyph interiors; antialiased edges are excluded. The normal-text threshold used here is 4.5:1.

| Region | Before | Final foreground / background | Final ratio |
| --- | ---: | --- | ---: |
| Detail update time | 1.71:1 | `#545456` / `#F2F2F7` | 6.77:1 |
| Provider, branch, duration | 4.00:1 | `#595959` / `#FFFFFF` | 7.00:1 |
| Elapsed and metadata values | 3.44:1 | `#595959` / `#FFFFFF` | 7.00:1 |
| Section headers | 3.29:1 | `#545456` / `#F2F2F7` | 6.77:1 |
| Approval button | 4.25:1 during the first tint correction | `#005CBF` / `#D1E2F4` | 4.84:1 |
| Light status text | — | `#000000` / `#FFFFFF` | 21.00:1 |
| Dark status text | — | `#FFFFFF` / `#1C1C1E` | 17.01:1 |
| Dark secondary text | 5.20:1 | `#B0B0B0` / `#1C1C1E` | 7.85:1 |
| Dark workspace/update time | 5.32:1 | `#A6A6A6` / `#000000` | 8.63:1 |

The final approval glyph core is at pixel (378, 1716), update-time core at (204, 1003), and Workflow jobs header core at (351, 1087) in `images/build-detail.png` (1206×2622). Individual native system dialogs, disabled controls, and material-composited states are outside this pixel sample.

## Native UI reproduction

After generating and building the Debug test scheme, choose an installed simulator identifier:

```sh
task_simulator_id='YOUR_SIMULATOR_ID'
xcrun simctl ui "$task_simulator_id" content_size accessibility-extra-extra-extra-large
xcodebuild test-without-building \
  -project ios/BuildNotifier.xcodeproj -scheme BuildNotifier \
  -destination "platform=iOS Simulator,id=$task_simulator_id" \
  -derivedDataPath build/polish-sim -parallel-testing-enabled NO \
  CODE_SIGNING_ALLOWED=NO
```

`NativeFlowTests` covers project navigation/search recovery, loaded-detail fixture replacement and invalid-route recovery, and repository/connection identity through duplicate-project pipeline selection. It stops at confirmation and submits no provider action. CI runs this target alongside unit tests. Test screenshots are retained as XCTest attachments; selected stress captures are linked below.

| Capture | Native state |
| --- | --- |
| [Worst workflow](images/qa/compact-worst-jobs.png) | Long job reached by scrolling at maximum text size |
| [Empty workspace](images/qa/compact-empty.png) | Removed run returns to Projects with a recovery action |
| [One project](images/qa/compact-one-project.png) | Native navigation after switching fixture cardinality |
| [Deployment confirmation](images/qa/compact-deploy-confirmation.png) | APAC repository and connection selected without submitting |
