# runsnext backend

TypeScript/Hono API for the iPhone app, with Neon PostgreSQL, Vercel Queues, Apple authentication, provider polling, and APNs delivery. The fntune deployment uses Vercel and a dedicated Neon database. Credentials live in Vercel environment variables; Apple keys and local environment files are excluded from Git.

## Local development

Use Node.js 22.19 or later. From `backend/`:

```sh
npm ci
cp .env.example .env.local
# Populate .env.local with the development configuration.
npm run migrate
npm run dev
```

`npm run check` type-checks every API, worker and test. `npm test` runs integration tests against embedded PostgreSQL (PGlite); no external account or database is required. Tests exercise the real SQL schema and transactions with provider/Apple/APNs network boundaries stubbed. They do not establish that live signing, provider permissions, queues, or push delivery work.

`openapi.yaml` is the API contract (JSON syntax, valid YAML 1.2). IDs are opaque, dates are ISO 8601, and error bodies are `{error:{code,message}}`. All normal API routes require an account bearer token. Apple login, refresh/logout, and the OAuth callback have their own credential checks. Native clients use HTTPS and do not require CORS.

## Code map

| Change | Owner |
| --- | --- |
| HTTP validation and authentication requirements | `src/app.ts`; every private route names its session or widget middleware |
| Saved credentials, reconnect, project discovery, watching | `src/connections.ts` |
| Provider request contracts and HTTP translation | `src/providers/contracts.ts`, `src/providers.ts` |
| Idempotent commands and outcome reconciliation | `src/actions.ts` |
| Account-scoped dashboard and activity reads | `src/repositories.ts`, `src/activity.ts` |
| Poll leases, observations, and baseline rules | `src/monitor.ts` |
| Notification payloads, outbox delivery, registrations | `src/notifications.ts`, `src/registrations.ts`; APNs transport in `src/apns.ts` |
| Scheduled jobs and queue wire protocol | `src/jobs.ts`, `src/queue.ts`; platform entry points in `api/` |

`src/migrations.ts` discovers the same ordered migrations for production and embedded test databases. `/v1/projects` reports `watchLimit` from the policy enforced by watch mutations. A provider authentication failure marks only the credential version used by that request, so a late failure cannot revoke a newer replacement.

## Account and credentials

The iOS client generates a cryptographically random raw nonce, gives its SHA-256 hex digest to Sign in with Apple, and sends the raw nonce, identity token, and authorization code to `/v1/auth/apple`. The server checks Apple's JWKS, issuer, client ID, nonce, expiry, and token age. It also verifies the exchanged authorization-code identity belongs to the same Apple subject and nonce. Identity tokens are consumed once in the database, so a lost login response requires a new Apple authorization.

Access sessions expire after 15 minutes. Refresh tokens rotate atomically, expire after 30 days, and are stored as SHA-256 digests. Clients must serialize refresh attempts. A refresh revokes the preceding access session immediately. Account deletion first revokes the encrypted Apple refresh token, then cascades account data, provider credentials, sessions, events, device registrations, widget credentials, and activities. Failed Apple revocation preserves the account so deletion can be retried.

Provider tokens and Apple refresh tokens use AES-256-GCM with account/connection-bound authenticated data. Keep `CREDENTIAL_ENCRYPTION_KEY` outside the database in the deployment's secret configuration, independently generated from `SESSION_SIGNING_KEY`. Back up the encryption key securely; replacing it without re-encrypting existing rows invalidates stored credentials. Provider payloads and secrets are never logged or returned to clients.

APNs uses `APNS_KEY_ID` and `APNS_PRIVATE_KEY` by default. If this key is Sandbox-only, configure `APNS_PRODUCTION_KEY_ID` and `APNS_PRODUCTION_PRIVATE_KEY` together for TestFlight and App Store notifications. Production registrations use that override; Sandbox registrations continue using the default pair. Leave both override variables unset when the default key supports both environments. An incomplete override fails rather than silently using the wrong credential. Signing tokens are cached separately by environment and credential. These APNs settings do not replace `APPLE_KEY_ID` or `APPLE_PRIVATE_KEY`, which authenticate Sign in with Apple.

Vercel supports manual API tokens and integration installation OAuth. Register the exact callback `PUBLIC_BASE_URL/v1/connections/vercel/oauth/callback`; enable read access for projects, deployments, teams and user identity as needed by the token's scope. The app starts the external installation flow, and a single-use, ten-minute state binds the callback to its initiating account. Saved tokens never appear in callback URLs. Manual tokens enumerate the personal account and available teams; OAuth team installations use the returned team scope.

CircleCI uses a personal API token and currently discovers legacy followed GitHub/Bitbucket projects through API v1.1, matching the Mac app. Workflow reads/actions use API v2. CircleCI's newer GitHub App/API v3 project-discovery flow is not included in this beta. Ensure required projects are followed in CircleCI.

## Monitoring and actions

A minute-level cron dispatcher publishes project IDs to `build-notifier-polls` and due outbox IDs to `build-notifier-pushes`. Queue consumers acquire database leases and are idempotent. Polls establish a silent baseline; later changed states create activity events and notification outbox rows in the same transaction. Newly discovered historical terminal builds are not announced. Unwatching resets the baseline. Failures persist exponential backoff up to one hour; 401/403 responses mark the connection for reconnection.

The beta polls the latest five CircleCI pipelines, at most four workflows per pipeline, and refreshes up to twenty previously observed active workflows outside that window. It reuses workflow summaries and fetches jobs for active workflows, with a 240-second overall provider deadline per worker. Vercel polls twenty recent deployments plus known active deployments outside that window. This is a recent activity monitor, not a full history importer; projects with sustained activity beyond these windows can miss builds between polls. Ten watched projects per account is the default configurable limit. Dashboard freshness uses the oldest successful poll across watched projects; uninitialized projects report the Unix epoch until their baseline completes.

CircleCI approval revalidates the specific pending job immediately before the request. Cancel, retry (whole workflow), and branch deployment are also revalidated against current provider access. The optional deployment environment is passed as the `env` pipeline parameter only when supplied. Vercel deployments are read-only and link to the provider dashboard.

Every action requires an `Idempotency-Key`. Reusing a key with the same input returns the saved result; different input is rejected. Network/server errors after dispatch are saved as `uncertain`, never blindly retried. Approval and cancellation can reconcile from subsequent job/workflow evidence. Retry and deployment ambiguity remain uncertain because the provider lacks a reliable caller-idempotency lookup; users must inspect provider state before intentionally creating a new request. `/v1/actions/{id}` exposes the saved action outcome. A process interrupted after dispatch can leave `pending`; cron converts old pending requests to uncertain.

Activity events and push outbox data are retained for 30 days. Completed builds older than 30 days and action records older than 30 days are removed during maintenance. APNs delivery retries with persisted backoff, gives up after ten attempts, and discards invalid/rotated registrations. Monitor unsent outbox rows with `attempts >= 10`, project `last_error`/`failure_count`, stale project leases, and `actions.status='uncertain'` in operational dashboards. APNs is at-least-once: a crash after successful send but before marking delivery can resend; stable APNs IDs/collapse IDs limit visible duplication.

Live Activity registration accepts a device ActivityKit push token for an owned build. Updates use the agreed numeric Unix-second content state `{status,branch,projectName,updatedAt}` and end on completion. Expired registrations are removed after eight hours. Notification links use `buildnotifier://build?id=...` and also include `buildId` directly.

Widgets get a separate 90-day read-only bearer credential from `POST /v1/widgets/token` with `{deviceId}`. The extension calls `GET /v1/widgets/summary`; it cannot use account mutation endpoints. Reissue rotates that device's credential; device unregistration and account deletion revoke it. Store it in the shared Keychain, with display snapshots in the App Group. The system controls widget and Live Activity scheduling.

## Provisioning and release

1. Create a Vercel project with root directory `backend`, Node.js 24, and a plan supporting every-minute cron. Keep staging and production separate.
2. Connect a Neon database in the same region (`iad1` by default), set environment values, and run `npm run migrate` for each environment. Production builds apply forward-only migrations under a database lock before deployment. Preview builds never apply migrations; provision a separate database before testing schema changes in preview.
3. Configure Sign in with Apple for the iOS bundle identifier; supply its signing key, key ID, and team ID. Configure the app's Push Notifications capability and an APNs signing key. Use the matching sandbox/production registration environment.
4. Set the iOS backend URL, bundle ID, team, App Group and shared Keychain identifiers consistently. Vercel API tokens work without an integration. For optional browser authorization, register the Vercel integration and callback, then enable the client flag described in [iOS configuration](../ios/README.md#open-and-configure).
5. Link the Vercel project locally and pull its environment before testing queue publishing (`vercel link`, `vercel env pull .env.local`). `vercel.json` registers both queue consumers and the cron. Do not invoke queue handlers directly with user-controlled payloads; the SDK validates platform delivery.
6. Deploy staging, verify `/health`, complete real Apple login, both provider connections, project watching, actions against a disposable project, and notifications/Live Activities on a physical phone. Confirm invalid credentials show reconnect state and account deletion removes data.
7. Apply rate limits to authentication and mutation routes in Vercel Firewall before a public beta; review costs, database backups, privacy/support pages, and APNs monitoring. Then distribute via TestFlight.

The local tests and type checks are complete; live Apple/Vercel/Neon/APNs integration and physical-device delivery require the owner's service registrations and credentials.

## Reference contracts

- [Vercel Functions fetch handlers](https://vercel.com/docs/functions/functions-api-reference)
- [Vercel Queues SDK and trigger configuration](https://vercel.com/docs/queues/sdk)
- [Vercel external integration installation](https://vercel.com/docs/integrations/create-integration/submit-integration)
- [Vercel integration token exchange](https://vercel.com/docs/integrations/create-integration/vercel-api-integrations)
- [CircleCI API v2](https://circleci.com/docs/api/v2/)
- [Apple account deletion and token revocation](https://developer.apple.com/documentation/technotes/tn3194-handling-account-deletions-and-revoking-tokens-for-sign-in-with-apple)
- [ActivityKit push updates](https://developer.apple.com/documentation/activitykit/starting-and-updating-live-activities-with-activitykit-push-notifications)
