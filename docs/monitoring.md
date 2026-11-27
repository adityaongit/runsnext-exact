# Project monitoring

Both apps share the same watched projects, monitoring modes, and notification preferences. Open **Settings → Project monitoring** on iPhone or **Settings** on Mac to find each project's endpoints, verification status, and last delivery. Keep signed URLs and secrets in the provider settings or secret store.

## CircleCI

1. Create the CircleCI webhook endpoint in runsnext. In CircleCI **Project Settings → Webhooks**, enter that URL and signing secret and select **Workflow Completed** and **Job Completed**.
2. Run a disposable workflow to completion. In runsnext confirm the last delivery and **Verified** status, then select **Webhooks**. Run another workflow and check the resulting run, Activity entry, and alert.
3. For a project with an approval gate, finish its preceding jobs and confirm runsnext sees the pending approval. Job completion prompts a read of that workflow. Approval timing depends on the provider's workflow state.

Workflow completion covers externally triggered builds such as `SC@develop`. A start alert requires an optional signed pipeline signal. [CircleCI outbound webhooks](https://circleci.com/docs/guides/integration/outbound-webhooks/)

### Optional pipeline signals

Create the optional CircleCI signal endpoint in runsnext and set `RUNSNEXT_WEBHOOK_URL` and `RUNSNEXT_WEBHOOK_SECRET` as protected project environment variables. Add [the signal script](../scripts/circleci-signal.sh) to the monitored repository and use a runner with Python 3.9 or later. Run it after checkout as early as possible in the first executing job. Run the approval variant after the work in a gate's preceding job.

```yaml
- run:
    name: Signal workflow start
    command: bash scripts/circleci-signal.sh workflow-start || echo "runsnext signal unavailable"
```

Use `bash scripts/circleci-signal.sh approval-ready` for the gate. The script signs the request body and uses a stable ID for each signal. The backend checks the workflow in CircleCI before changing state or sending an alert. Grant the signing secret only to jobs in your trusted pipeline configuration. [CircleCI configuration reference](https://circleci.com/docs/reference/configuration-reference/)

## Vercel

1. Create the Vercel endpoint in runsnext. In Vercel's Webhooks settings, scope a new webhook to that project and choose deployment created, succeeded, error, and canceled.
2. Save the signing secret Vercel issues in runsnext. Trigger a deployment and wait for a final outcome to verify the endpoint.
3. Select **Webhooks** in runsnext and verify that a new deployment reaches the workspace, Activity, and the enabled devices.

Use **Manual refresh** if the project team cannot configure webhooks. **Refresh project** checks recent runs on demand. **Refresh projects** updates the provider catalog and can discover newly accessible projects. [Vercel webhook setup](https://vercel.com/docs/webhooks)

## Staging and cutover

1. Deploy the backend in an isolated Vercel environment with a separate Neon database or branch. Confirm the database endpoint is isolated before running `npm run migrate` in `backend/` using that environment's credentials. Set staging session and encryption keys. Configure an appropriate webhook ingress and Apple/APNs credentials for signed device checks.
2. Test signed deliveries, duplicates, out-of-order deliveries, wrong-project rejection, secret replacement, queue interruption, and push retry. Check that the current iPhone build still reads and updates the existing `/v1` resources. Run the checks first on disposable CircleCI and Vercel projects.
3. Stage signed builds with the same Apple account on both platforms. Edit the watchlist from each device, test production push and run deep links, then run the [release checks](testflight.md).
4. After deploying the migration to production, wait at least one hour for older polling messages to expire. Then migrate each real watched project to verified Webhooks or an explicitly chosen Manual refresh. Use the cron-authorized `GET /api/cron?check=cutover` readiness response. Require `ready: true` with both `legacy` and `unverified` at zero.
5. Set production `RUNSNEXT_LEGACY_POLLING=0`, deploy, and check the readiness response again. Remove the minute `/api/cron` entry from `backend/vercel.json` and deploy. Hourly recovery republishes stranded deliveries and pushes. Daily retention deletes bounded batches. Keep the old dispatcher and worker available during the rollback window.
6. Verify Neon enters Idle during a quiet period. Collect before/after compute time, database writes, and alert latency over a full day, then distribute the internal TestFlight builds.

Keep a record of each project's chosen mode and last verified delivery. During the rollback window, restore the dispatcher schedule and enable `RUNSNEXT_LEGACY_POLLING` for projects deliberately returned to legacy monitoring. Repair or rotate a failed webhook to keep event delivery for projects in Webhooks mode. [Neon scale to zero](https://neon.com/docs/introduction/scale-to-zero)
