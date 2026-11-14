# Untangle decision log

Scope: runsnext iOS app, widgets, shared Swift package, backend, and their build/test boundaries. Requested 2026-11-14. Both optional additions selected: remove comments that only restate code; remove or repair tests that do not detect real regressions. Preserve native UI, API field names, account isolation, signing identifiers, saved preferences, action idempotency, and monitoring behavior.

Baseline: clean `main` at `c3df6d1`; fetched origin. Core 10/10, client 26/26, backend 24/24 tests pass; backend typecheck passes. Initial audit was read-only, with independent iOS, backend, and core/contract reviews. References below identify the baseline locations.

## Decisions and the problems they solve

### 1. Own account activation, resource refresh, and platform events explicitly

- `App/AppStore.swift:98–104,129–135` repeats account activation. `App/BuildNotifierApp.swift:61–64` independently assembles a foreground sequence and inspects widget credentials. The scene must know internal service ordering.
- `App/BuildNotifierApp.swift:17–28,48–50,71` and `App/AppStore.swift:352–363,480–484` communicate using duplicated UserDefaults keys and notification payload conventions for installation identity, APNs tokens, and pending links.
- `AppStore.swift:142,185` silently drops overlapping loads. Callers following a mutation cannot rely on an awaited refresh fetching their change. Workspace fields are published piecemeal although setup needs one coherent result.
- Account-generation guards are scattered across requests. Cache keys have no account identity. Cleanup and invalidation depend on remembering all consumers.
- `Services/LiveActivityManager.swift:29,55` registers the same initial token through two paths; untracked state observers and retries outlive their owning operation.

Design: one application lifecycle entry point; an installation/platform-event boundary; awaitable/coalesced resource loads with explicit post-mutation invalidation; coherent workspace snapshots; account-bound cache access and cancellation. Keep platform timers in their platform owner. Keep the existing independent widget credential.

### 2. Make portable client contracts a shared foundation

- `Models/APIModels.swift:27` and `Views/BuildComponents.swift:8,13,19` remap approval independently, while `BuildNotifierWidgets.swift:191–206` has another status interpretation.
- `APIModels.swift:163–168` and `BuildNotifierWidgets.swift:209–214` duplicate build links. Widget date parsing at `82–86` repeats the fractional/whole-second fallback in `APIModels.swift:138–142`.
- Widget response DTOs and app snapshot projection duplicate summary fields and mapping.
- `BuildDetail` repeats the entire `BuildSummary` field list and reconstructs it. Adding a summary field requires coordinated edits to both declarations and projection.
- `Shared/BuildActivityAttributes.swift` nests a portable wire state inside ActivityKit. The host contract test consequently checks a fixture constant instead of decoding the actual state type.
- `ios/Package.swift:10` maintains a one-line explicit source list plus exclusions; shared pure contracts are unavailable to host tests despite being needed by both native targets.

Design: shared portable status/link/date/summary/ActivityKit-state contracts used by app, extension, and host tests, with UI presentation kept separate. Compose build detail from its summary while retaining flat JSON. Retain the imported public raw-provider/core API and its real behavior tests; unused by the app is not proof that a public package type is dead.

### 3. Colocate feature components and decisions

- `Views/DashboardView.swift` owns `BuildFilter`, `BranchSummaryRow`, and `BuildDurationView` used elsewhere. `BuildDetailView.swift:247` owns general duration formatting. `ManageProjectsView.swift:76` owns setup's project toggle. `SettingsView.swift` owns connection entry and notification status used by setup.
- `ProjectPresentation.swift:33` exposes a three-branch selector used only by tests; Dashboard independently implements `.prefix(3)` and search/filter matching. Tests and production can disagree.
- `SetupView` and `ManageProjectsView` independently repeat the ten-project limit and its copy, separately from the backend's authoritative configurable limit.
- `AppStore.start` and `PreviewSupport` build inconsistent versions of demo state; screenshot route and appearance parsing are split across AppStore and RootView.
- Action views repeat string actions, generic request result interpretation, and request-ID conventions.

Design: feature folders with their reusable components and domain decisions together; one production branch-selection policy; one client watch-limit policy with server authority; one Debug launch/fixture configuration; explicit action state/value types rather than caller-specific generic parameters. Preserve all existing screens, native controls, confirmations, and deep-link routes.

### 4. Own connected-provider lifecycle and provider operations

- `backend/src/app.ts:24–39,110–165,196–205`, `monitor.ts:77–91`, and tests repeat credential authenticated-data formatting and reconnect policy.
- Invalid replacement credentials and failures of an already-saved credential need different effects; the current callers must remember the distinction.
- `providers.ts:10,145–151` takes `action:string`, an optional build ID, and a generic input dictionary. Pipeline-only arguments leak into workflow actions, and unknown workflow strings fall through to cancellation.
- Provider metadata `pipelineId`, `gitType`, and `gitRepoId` is produced then discarded or never consumed.

Design: a connected-provider boundary owns credential sealing/opening and saved-credential failure handling. Use typed workflow/pipeline commands. Provider HTTP adapters depend on the data they need, not incidental persistence internals. Remove confirmed unused metadata, retaining persisted metadata actually used by polling (slug/team scope).

### 5. Separate HTTP authentication, action execution, and read models

- `app.ts:62–104` makes routes public or widget-scoped by registering them before general session middleware. Moving a handler can silently change its authentication requirements.
- `app.ts:207–244` mixes Hono responses, authorization revalidation, idempotency, SQL, and provider effects in one nested action function.
- Action reconciliation in `monitor.ts:64–67` and interrupted-action maintenance at `108` are governed by the same action semantics but live elsewhere.
- Repository grouping/freshness/query logic (`app.ts:182–193`) lives inside the HTTP factory and is reused by the widget route through an implicit closure.

Design: explicit public, session, and widget route groups; a typed action service owns idempotency and reconciliation; an account-scoped read model owns repository projection/freshness. HTTP handlers validate and translate requests/results. Preserve ownership checks, status codes, flat payloads, and the no-repeat rule for ambiguous actions.

### 6. Own monitoring, notification, and queue protocols

- `api/cron.ts:7–9` and `api/queues/poll.ts:10–12` repeat queue topics/options. Poll/push handlers repeat UUID payload validation and retry policy.
- Publishing alerts after a committed poll is a required call-order convention in the entry point. Deadlines and kind/key conventions are spread across adapters and monitor.
- Active/terminal status sets repeat in `types.ts:21`, `app.ts:188`, `monitor.ts:82,110`, and provider action mapping.
- `monitor.ts:20–29,45–63` embeds ActivityKit payloads, device alert payloads, and outbox persistence in observation processing. `apns.ts:55–79` interleaves outbox delivery lifecycle with HTTP/2 transport.

Design: one queue protocol/adapter and polling job operation; canonical lifecycle sets; notification payload/outbox domain separated from observation acceptance and APNs transport. Keep transactional event/outbox creation, leases, minute alignment, persistent backoff, and token-rotation validation.

### 7. Clean comments and tests after structural work

- Remove comments that restate implementation, including imported model narration; retain provider/platform constraints, security invariants, compatibility notes, and public semantics that code alone cannot convey.
- `backend/tests/backend.test.ts:29` loads only migration 001, while production discovers all migrations. Share migration discovery with execution remaining database-specific.
- The ActivityKit fixture test at `backend/tests/backend.test.ts:252` accepts three possible fixture shapes; assert the actual agreed shape.
- The polling schedule test repeats the implementation SQL expression; assert observable scheduling timestamps instead.
- The host ActivityKit test only checks static fixture data because the actual type is platform-nested; test the real portable state.
- `SetupProgressTests` compares a parsed value to another identically constructed value; replace that redundant assertion with a rotated session sharing the same account subject.

Design: behavior-focused tests at the real production boundaries. Retain meaningful isolation, lease, backoff, decoding, ordering, token-rotation, and idempotency tests. Run controlled mutations to establish that key regression assertions fail when the protected behavior is broken.

## Required special cases to retain

- Apple and OAuth user cancellation; OS notification authorization distinctions; unavailable ActivityKit.
- One authenticated 401 retry with serialized refresh and preserved idempotency key; never replay ambiguous network mutations automatically.
- No cached protected detail after 401/403/404; nonfatal cache failures.
- Independent widget credential, fingerprint checks, and rejection of late account responses.
- Bounded provider windows/deadlines and pagination; provider-specific approval holds; Retry-After; APNs host/topic/end-event rules.
- Polling leases, monotonic terminal observations, silent initial baseline, historical-backfill suppression, recovery cron, persistent backoff, and at-least-once delivery.
- Legacy setup migration and existing persisted key/signing/configuration compatibility.
- Minute foreground polling, requested widget schedule, debug-only demo/screenshot behavior.

## Verification and completion

No dependency upgrades, product redesign, production data changes, or service deployment are required by this refactor. Completion requires passing baseline behaviors/builds and independent follow-up reviews with no material structural findings left.

### Follow-up review findings

- Apply the reload-generation rule to failures as well as values: an invalidated network request can throw a cancellation/timeout after a newer load succeeds. That obsolete error must not replace current UI state. A regression test and controlled mutation cover each path.
- Finish account teardown at its owning boundary: mutation sheets currently handle thrown errors locally while read methods report 401s globally. Terminal session rejection must clear authentication once, irrespective of the feature issuing the request.
- End detached OS Live Activities on account invalidation, rather than only canceling their observers. Generation checks must also prevent old asynchronous unregister cleanup from removing a new observer.
- Mark a saved provider credential for reconnect only if it is still the credential that failed. A token replacement can finish while an old poll is awaiting its 401; compare-and-set prevents that stale failure from disabling the replacement.
- Keep local preference/watch mutations independent of provider discovery. Invalidate old workspace reads and publish successful mutation results locally; reload the build feed only when required.
- Remove unused legacy unscoped cache files during migration while preserving account directories. The unknown owner of the old cache cannot be inferred safely; its first offline upgrade requires a fresh sync to populate the account-scoped cache.
- Require observation commits to own a poll lease. Tests now drive real polling rather than a test-only lease bypass, and acquisition avoids ineligible revoked connections.
- Keep authentication infrastructure errors separate from rejected identities: verification failures and revoked sessions produce 401; database/signing-configuration failures produce 500 and do not invalidate a valid client account.
- Apply credential-version checks to polling failure accounting too. A retired token's late failure releases its own lease without replacing the newly saved token's schedule or failure reset. Connection/project lock order matches replacement transactions.
- Keep branch history only in the production project history model. Branch summaries need the latest run, so remove their test-only history copy and repeated sorting.

### Implemented structure

- Native screens and their reusable components now live under feature `UI` folders; portable decisions live in adjacent `Domain` folders. Stable contracts live in `Shared/Contracts`, with Apple adapters and rendering separated from them.
- Shared details compose a summary and retain the flat wire/cache encoding. App and widget use the same link/date/snapshot projection and canonical status normalization. The public imported Core API remains intact.
- `AppStore` owns lifecycle and account transitions, with cohesive workspace/build/notification operations. Typed platform events replace preference-key and NotificationCenter coordination. Resource gates coalesce readers and invalidate obsolete results and errors. Immutable action requests preserve retry identity and parameters.
- Backend domain services own connected-provider access, actions, observation, notifications, read models, registrations, and authorization. HTTP routes attach credential scope explicitly. Stable storage ports do not import the production Neon adapter. Queue entry points call a complete polling job operation.
- The projects response adds an optional-compatible `watchLimit`; the same server policy enforces the limit. Older servers use the existing client default.
- Comments that repeat implementation were removed. External provider/platform constraints, account/security invariants, and persisted compatibility notes remain. Test-only alternate production paths and fixture-only assertions were replaced by behavior checks.

### Review evidence

Independent reviews covered the original architecture, implemented iOS/runtime changes, shared contracts/features, and backend changes. Follow-up reviews verified every required finding above, including the final branch-summary and credential/backoff changes. Reviewers reported no further material issues. Required provider/platform special cases remain for the documented external constraints.

Eleven controlled mutations were detected and restored: backend idempotency-before-revalidation, poll-lease ownership, session-route authentication, approval validation, credential reconnect versioning, authentication infrastructure classification, replacement/backoff versioning; client obsolete success, obsolete failure, terminal-session rejection; and intersecting branch search/status filtering.

### Final verification

| Check | Result |
| --- | --- |
| Shared Core behavior tests | 10 passed |
| Portable client/runtime/contract tests | 46 passed |
| Backend behavior/integration tests | 42 passed |
| Backend TypeScript check | Passed |
| Xcode Debug app/extension/test-bundle build for iOS Simulator | Passed |
| Xcode Release app/extension build for iOS Simulator | Passed |
| Backend import graph | 26 modules, zero cycles, no domain import of the Neon adapter |
| Controlled regression mutations | 11 detected, all sources restored |
| Whitespace and tracked-file review | Passed; no credentials, local configuration, generated projects, or build artifacts included |

Xcode 27.2 was used. No Simulator device/runtime is installed, so the native XCTest bundle was compiled while the portable tests ran on the host. Physical Apple sign-in, APNs, widget scheduling, and Live Activity account-switch behavior were not rerun. Those remain signed-device release checks rather than claims established by these builds.

The refactor is complete on `refactor/untangle-codebase`. All initial decisions and required review findings are resolved; independent reviewers have no material structural issues left. The architecture map and repository guidance now point future changes to their owning feature or domain boundary.
