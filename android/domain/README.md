# android/domain

The Swift policies from `Packages/RunsnextCore` and `Packages/RunsnextClient` in plain TypeScript, for the Android app's data module (`app.ts`, running on Hermes). There are no runtime dependencies, nothing from Node, Bun or the DOM, no clock and no random source. Anything that needs the time takes a `now` argument, and anything that needs an id takes one from the caller.

```sh
cd android/domain
bun install        # dev only: typescript, @types/bun
bun test           # 89 tests, 11 files
bun run typecheck  # tsc on src/ (no ambient types, ES2020 lib) and on test/
```

`src/index.ts` exports everything. The `tsconfig.json` for `src/` has `types: []` and no DOM lib, so a Node, Bun or browser API in the sources fails the type check.

## How the Swift maps to TypeScript

- **Wire data is plain objects.** A field that is missing or null comes back as `undefined`, and dates come back as `Date`. So `JSON.stringify` of a decoded value writes the same wire JSON again, and that is how the offline cache saves it (`CachedWorkspaceSnapshot`). One difference: Swift's encoder writes whole seconds, and `JSON.stringify` keeps milliseconds.
- **Computed properties become functions.** A function lives in a `const` that has the same name as its type, for example `BuildSummary.isDeployHold(build, branches)` or `BuildStatus.isPending(s)`.
- **View models come pre-computed.** `MergedBranchRow`, `MergedRepoCardModel`, `WorkspacePresentation`, `ProjectCardModel` and the request types are filled in by `make`/`build`, so the UI binds to their fields.
- **Enums become string unions.** Swift's raw values are used, for example `"on_hold"` and `"infrastructure_fail"`. An enum that carries a value becomes `{ kind: ... }`.
- **Decoding follows `Codable`, in `src/json.ts`.**
  - A required key that is missing or null throws.
  - An optional key with the wrong type also throws.
  - Integers must be integral numbers.
  - An unknown `provider`, `monitoringMode`, `followMode` or hook `kind` throws, which fails the whole response, as on iOS. An unknown webhook-switch `outcome` reads as `error`. Unknown build statuses read as `unknown`.
  - Dates use `APIJSON`'s ISO 8601 rules: the fraction is optional and is truncated to milliseconds.

## Module map

| TypeScript | Swift source |
| --- | --- |
| `src/json.ts` | `APIJSON.swift` (date rules) and `Codable`'s decoding rules |
| `src/text.ts` | Foundation behavior the policies rely on: whitespace sets, `localizedCaseInsensitiveContains/Compare`, `max(by:)`, `Int(String)` |
| `src/core/buildStatus.ts` | `BuildStatus.swift` |
| `src/core/deployEnvironment.ts` | `DeployEnvironment.swift`, `ProductionBranchMatcher.swift` |
| `src/core/build.ts` | `Build.swift` (with `PullRequest`, `WorkflowInfo`) |
| `src/core/project.ts` | `Project.swift` (with `BranchInfo`, `LastBuildInfo`, `User`), `WatchedProject.swift` (with `FollowMode`) |
| `src/core/vercel.ts` | `VercelDeployment.swift`, `VercelProject.swift`, `WatchedVercelProject.swift` |
| `src/core/workflowJob.ts` | `WorkflowJob.swift` (with `PendingApproval`, `ArmedAutoApproval`) |
| `src/core/repoCard.ts` | `RepoCard.swift` (with `BranchActivity`, `BranchDeployment`, `WorkflowSpan`) |
| `src/core/repositoryGrouper.ts` | `RepositoryGrouper.swift` |
| `src/client/api.ts` | `APIModels.swift`: the /v1 types and their decoders, `APIError`, plus `DeviceRegistration` (the `PUT /v1/devices` body, with `fcm`) |
| `src/client/apiClient.ts` | The pure parts of `APIClient.swift`: `apiErrorFromResponse` and `pathComponent` |
| `src/client/workspace.ts` | `Workspace.swift` (workspace, monitoring, hooks, switch results, `MonitoringState`), `WatchlistPolicy.swift` |
| `src/client/parity.ts` | `ParityPresentation.swift` (merged repository cards, deploy badges and holds, reordering) |
| `src/client/projectPresentation.ts` | `ProjectPresentation.swift` (with `BuildFilter`) |
| `src/client/productionBranches.ts` | `ProductionBranches.swift` |
| `src/client/runCopy.ts` | `RunCopy.swift` (`RunCopy`, `ActionPromptCopy`, `PipelineCopy`) |
| `src/client/buildAction.ts` | `BuildAction.swift`, with `ActionResponse` from `APIModels.swift` |
| `src/client/buildDuration.ts` | `BuildDuration.swift` |
| `src/client/runSpan.ts` | `RunSpan.swift` |
| `src/client/activityDays.ts` | `ActivityDays.swift` |
| `src/client/notificationState.ts` | `NotificationState.swift` |
| `src/client/setupProgress.ts` | `SetupProgress.swift` (`UserDefaults` becomes any string key-value store; a `Map` works) |
| `src/client/sessionIdentity.ts` | `SessionIdentity.swift` |
| `src/client/safeLink.ts` | `SafeLink.swift` (returns checked strings, not `URL`) |
| `src/client/widgetSnapshot.ts` | `WidgetSnapshot.swift` |

| Test | Swift tests |
| --- | --- |
| `test/statusAndGrouping.test.ts` | `Packages/RunsnextCore/Tests/.../StatusAndGroupingTests.swift` |
| `test/parityPresentation.test.ts` | `ios/RunsnextTests/ParityPresentationTests.swift` |
| `test/contract.test.ts` | `ClientTests.swift` (ContractTests, APIClient error mapping), `SharedContractTests.swift` |
| `test/projectPresentation.test.ts` | `ClientTests.swift` (ProjectPresentationTests) |
| `test/productionBranches.test.ts` | `ProductionBranchesTests.swift` |
| `test/buildRequest.test.ts` | `BuildRequestTests.swift` |
| `test/notificationState.test.ts` | `NotificationStateTests.swift` |
| `test/setupProgress.test.ts` | `SetupProgressTests.swift` |
| `test/webhookMonitoring.test.ts` | `WebhookMonitoringTests.swift` |
| `test/fixtures.test.ts` | The `contracts/examples/*.json` fixtures, decoded and merged. Expected values were printed by Swift on the same inputs |
| `test/swiftParity.test.ts` | Edge behaviors read from Foundation (dates, URL encoding, collation, number formats) |

## What is not ported

| Swift | Why |
| --- | --- |
| `SessionVault.swift`, `WidgetCredentials.swift` | Keychain and App Group storage. Android uses Exact's encrypted secrets. |
| `CacheStore.swift` | File I/O. Android caches in SQLite: save `JSON.stringify` of a decoded value and read it back with its decoder. |
| `APIClient.swift` (transport) | HTTP, session refresh and retries are the data module's job (phase 4). Its error mapping and path escaping are ported. |
| `AsyncReload.swift` | A Swift-concurrency coordinator for shared in-flight loads. The data module owns its own loading. |
| `AppleSignInNonce.swift` | Apple sign-in only. Android signs in with Google. |
| `LiveActivityContentState.swift` and `live-activity.json` | ActivityKit only. Android plans an ongoing notification instead. |
| `AppUpdate.swift`, `UpdateCopy` and `app-versions.json` logic | App Store and TestFlight updates. The fixture still decodes. |
| `InstallationState.swift`, `AppPlatformEvents.swift` | `UserDefaults` and APNs platform glue. |
| Encoders for raw provider models | The Android app reads only `/v1`. The CircleCI and Vercel types decode for the grouping policies. |
| `Codable` for `WatchedProject`, `WatchedVercelProject` | These are local persistence formats on iOS. |
| `iconName`, `Provider.symbol`, `DeployEnvironment.badgeIcon` | SF Symbol names. Android picks its own icons. |
| `Packages/RunsnextDesign` | SwiftUI presentation. |

## Where the port can differ from Swift

- **Strings.**
  - Swift counts grapheme clusters and compares strings by canonical equivalence. The port counts code points and compares UTF-16 code units. They agree for text without combining marks.
  - Swift splits `"\r\n"` as one character, so a merge-commit body with CRLF line endings yields a different PR title.
- **Collation and formatting.** These use `Intl` through `localeCompare` and `toLocale*String`, and are called only inside functions. Exact's Android Hermes bundle includes Intl; its Linux host lacks `Intl.Collator`. `dayTitle` and `showAllBranches` follow the device locale, as Swift's do.
- **Dates.**
  - Apple's parser also accepts some malformed forms, such as two-digit years, `+05` offsets and a trailing `ZZ`. The port rejects them; the server always sends `toISOString()` output.
  - Dates before 1582 use Foundation's Julian calendar in Swift. `DISTANT_PAST` copies Swift's `distantPast` value.
- **Ties and duplicates.**
  - Where Swift breaks a tie by dictionary order (`deployWorkflowsNewestFirst`, `newestPerTarget` with equal times), the port keeps first-seen order.
  - Duplicate project ids, where Swift's `Dictionary(uniqueKeysWithValues:)` would trap, keep the last one.
- **Character classes.** `ProductionBranches` forbids Unicode control and format characters in the BMP only. Swift also forbids astral format characters, such as tag characters.
- **URLs.** `SafeLink.web` returns the string as given. Swift returns a percent-encoded `URL`.
