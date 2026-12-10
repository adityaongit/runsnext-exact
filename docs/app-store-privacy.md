# App Store privacy answers and beta review notes

These answers come from the same code facts as the public [privacy policy](../backend/public/privacy.html) (served at `PUBLIC_BASE_URL/privacy`). Change all three together: this file, the page, and the apps' `PrivacyInfo.xcprivacy` manifests. Checked against the code on 28 November 2026.

## App Store Connect: App Privacy

**Privacy policy URL:** `PUBLIC_BASE_URL/privacy`. **Support URL:** `PUBLIC_BASE_URL/support`. Use the same values for `RUNSNEXT_PRIVACY_URL` and `RUNSNEXT_SUPPORT_URL` in the app builds.

**Do you or your third-party partners collect data from this app?** Yes.

**Tracking:** No. The apps contain no advertising or analytics SDK, link no collected data with third-party data for advertising, and share nothing with data brokers. Both manifests set `NSPrivacyTracking` to false with no tracking domains.

### Data types

| App Store data type | What it is in runsnext | Linked to the user | Used for tracking | Purpose |
| --- | --- | --- | --- | --- |
| Identifiers → User ID | Sign in with Apple's app-scoped user identifier (`accounts.apple_subject`) and the runsnext account ID | Yes | No | App Functionality |
| Identifiers → Device ID | The random installation ID the app creates (`InstallationState.deviceID`), stored with the device's APNs token in `devices`; Live Activity push tokens in `live_activities` | Yes | No | App Functionality |
| User Content → Other User Content | Provider connections (encrypted CircleCI/Vercel tokens, provider account name), project names and repository links, build and deployment details (branch, commit message first line, author username or name, pull request number/title/link, workflow and job names, environment, preview link, times), activity history, requested actions and outcomes, webhook secrets (encrypted) and deliveries, alert preferences | Yes | No | App Functionality |
| Diagnostics → Crash Data | Sentry crash reports from both apps | No | No | App Functionality |
| Diagnostics → Other Diagnostic Data | Sentry error diagnostics from both apps | No | No | App Functionality |

Notes behind the answers:

- **Contact Info: not collected.** The iPhone app sets `requestedScopes = []`, the Mac request asks for no scopes, and the server reads only the identity token's `sub`. No name or email address is stored.
- **Diagnostics are not linked** on the condition that the Sentry setup, added in a parallel change, sends no account identifier, user ID or token. If that setup ever attaches a user or account ID, change both rows to linked. If it sends performance traces, add **Diagnostics → Performance Data** (not linked, App Functionality). The Sentry rows belong to that change: answer them when the Sentry SDK ships in the submitted build, and add `NSPrivacyCollectedDataTypeCrashData` and `NSPrivacyCollectedDataTypeOtherDiagnosticData` (not linked) to the app manifests there.
- **Device ID** is declared because the installation ID and push tokens are stored against the account. The current manifests list only User ID and Other User Content; add `NSPrivacyCollectedDataTypeDeviceID` (linked, App Functionality, no tracking) so the manifests match this answer.
- **Provider API tokens** have no App Store category of their own. They are declared within Other User Content, like the manifests. They never leave the server except in calls to the provider that issued them.
- **Usage Data: not collected.** Approve, retry, cancel and deploy requests are stored because they are the feature (idempotency and outcome), not to measure use. There is no product analytics.
- **IP address.** Vercel processes the address of each request to serve it. The server keeps only a keyed HMAC digest of it in the rate-limit counters, never uses it for location, and deletes the counter in the daily clean-up after its window ends. It is not declared as Coarse Location.
- **Data not collected:** Health and Fitness, Financial Info, Location, Sensitive Info, Contacts, Browsing History, Search History, Purchases, Audio, Photos or Videos, Gameplay Content, Customer Support content, Advertising Data.

### Retention and deletion facts for reviewers' questions

- In-app account deletion: iPhone Settings → Account → **Delete account**; Mac Settings → **Delete Account…**. `DELETE /v1/account` first revokes the Sign in with Apple refresh token with Apple (`/auth/revoke`), then deletes the account row, which cascades to every account table, and removes the account's rate-limit counters. If revocation fails, nothing is deleted and the user can retry.
- Retention: activity, queued alerts, actions, webhook deliveries and finished builds 30 days; Live Activity registrations at most 8 hours; sessions 30 days after the last refresh; widget credentials 90 days; everything else until the user removes it or deletes the account.

## TestFlight beta review notes (external testing)

Paste the text below into TestFlight → External Testing → Test Information → **Beta App Review Information**, and the same text into **App Review Information → Notes** for the App Store submission. Replace the bracketed lines before sending.

> runsnext follows CircleCI builds and Vercel deployments. After signing in, the user connects a CircleCI or Vercel account with a personal API token, chooses projects to watch, and sees their latest runs on the dashboard, in widgets and in Live Activities, with a notification when a run changes state. For CircleCI, a user can approve held jobs, retry or cancel a workflow, and start a pipeline for a branch. Vercel deployments are read-only and link to the Vercel dashboard.
>
> Sign-in uses Sign in with Apple only; use any Apple ID. The app then needs a CircleCI or Vercel account to show data. We have provided a token for a demo account that contains only sample projects:
>
> [Provider: Vercel or CircleCI]
> [Token: paste the demo token here, in App Store Connect only]
>
> Demo path:
> 1. Open runsnext and tap Sign in with Apple.
> 2. In Set up runsnext, choose the provider above and paste the token into API token.
> 3. Turn on the sample project and continue.
> 4. Allow notifications when asked.
> 5. The dashboard shows the sample project's recent runs. Tap a run to see its details and jobs. [If CircleCI: the run named "approval" is waiting for approval; Approve is in its detail screen.]
> 6. Settings → Account → Delete account removes the account and all its data on the server and revokes Sign in with Apple.
>
> The token is read by our server only, stored encrypted, and never shown in the app, notifications or widgets. Beta feedback goes through TestFlight.

What the owner sets up before submitting:

- A dedicated CircleCI or Vercel account (or team) holding only sample projects, and a token scoped to it. Keep the token out of this repository and out of any file; enter it only in App Store Connect. Revoke it after review.
- At least one recent run on the sample project, so the dashboard is not empty. For CircleCI, a workflow held at an approval job lets the reviewer try Approve; for Vercel there are no actions to try.
- The App Review contact fields in App Store Connect (name, phone, email). They are the owner's facts and are not part of this file.
- The [rate limits](../backend/README.md#rate-limits) allow 20 sign-ins per 10 minutes from one network; raise `RATE_LIMIT_SIGN_IN_MAX` if a review team or office signs in in bulk.
