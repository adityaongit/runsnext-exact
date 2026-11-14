# Architecture and ownership

The native app, widgets, and backend share wire contracts, not provider secrets. The public `BuildNotifierCore` package retains the imported Mac provider models and repository grouping API.

## iOS

| Change | Start here |
| --- | --- |
| Account startup, foreground entry, sign-out, pending links | `BuildNotifier/App/AppStore.swift` and its focused feature extensions |
| APNs callbacks and installation identity | `Services/Portable/AppPlatformEvents.swift`, `Services/Portable/InstallationState.swift` |
| Shared asynchronous read/reload rules | `Services/Portable/AsyncReload.swift` |
| Account transport, refresh-token rotation, local caching | `Services/Portable/` |
| Apple authorization and Live Activity observation | `Services/Platform/` |
| Project grouping, search, branch priority, watch policy | `Features/Projects/Domain/` |
| Confirmed build/pipeline requests and elapsed duration | `Features/Builds/Domain/` |
| A screen or a reusable feature component | The owning `Features/<Feature>/UI/` folder |
| API dates, links, summaries/details, widget snapshots, ActivityKit content | `Shared/Contracts/` |
| Status icons and colors | `Shared/Presentation/BuildStatusPresentation.swift` |
| Widget fetching or configuration | `BuildNotifierWidgets/` |

The app composes platform services. UI code calls the application facade rather than reconstructing startup or foreground service sequences. Platform events are typed and retain cold-start links through one installation-state owner. Portable code has no dependency on SwiftUI, ActivityKit, or app screens, so the same sources run in host tests.

Shared build details contain a summary plus jobs and actions, while encoding the existing flat API JSON. Widgets reuse the date/link/summary projection contracts and retain their separate read-only credential. App and widget status rendering deliberately retain their existing surface-specific appearances; status normalization has one source.

Resource readers share in-flight work. Mutations explicitly invalidate it before asking for fresh data. Account changes invalidate work and select an account-bound cache. Action requests retain immutable parameters and one request identity across retries.

## Backend

| Concern | Owner |
| --- | --- |
| HTTP composition, validation, explicit credential scopes | `src/app.ts` |
| Apple and session authentication | `src/auth.ts` |
| Connection ownership, provider credentials, watch selection/discovery | `src/connections.ts` |
| Provider HTTP formats and typed operations | `src/providers.ts`, `src/providers/contracts.ts` |
| Action idempotency, outcome classification, reconciliation | `src/actions.ts` |
| Repository/build summaries and activity pagination | `src/repositories.ts`, `src/activity.ts` |
| Polling lease, observation acceptance, baseline and terminal-state rules | `src/monitor.ts` |
| Notification payloads, transactional outbox, delivery state | `src/notifications.ts` |
| APNs HTTP/2 and signing | `src/apns.ts` |
| Dispatch, post-poll publication, maintenance | `src/jobs.ts` |
| Vercel queue topics, payloads, retry adapter | `src/queue.ts` |
| Device/widget/Live Activity registration | `src/registrations.ts` |
| Optional Vercel browser authorization | `src/vercel-authorization.ts` |
| Stable database ports versus the Neon/WebSocket adapter | `src/storage.ts`, `src/db.ts` |

The HTTP layer authenticates a request and translates it into a domain operation. Domain code owns its account checks and persisted invariants. Provider adapters receive provider access/project values rather than database rows. Queue entry points call job operations; they do not assemble polling and notification side effects themselves.

Database migrations are forward-only. Production and embedded-database tests discover the same migration set. Tests use stubbed external services and a real embedded PostgreSQL-compatible database, preserving account isolation, leases, idempotency, and outbox behavior without live credentials.

## Verification boundaries

Run the commands in [AGENTS.md](../AGENTS.md). Host tests exercise portable production code; the Xcode target also compiles the native UI and Apple adapters. Compilation does not establish physical-device sign-in, push delivery, widget scheduling, or Live Activity behavior. Those checks remain in the [release checklist](ios-release.md).
