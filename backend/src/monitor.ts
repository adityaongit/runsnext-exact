import { randomUUID } from 'node:crypto';
import type { Database, Query } from './db.js';
import { one } from './db.js';
import { decrypt } from './crypto.js';
import { ProviderError, terminal, type Build, type Connection, type Preferences, type Project, type ProviderBuild, type StoredBuild } from './types.js';
import type { ProviderClient } from './providers.js';

export function acceptsObservation(previous: Build | undefined, next: ProviderBuild) {
    if (!previous) return true;
    if (terminal(previous.status) && !terminal(next.status)) return false;
    // Provider timestamps have coarse granularity; equal timestamps may still carry status changes.
    if (terminal(previous.status) && terminal(next.status) && previous.status !== next.status && next.finishedAt && previous.finishedAt
        && Date.parse(next.finishedAt) <= Date.parse(previous.finishedAt)) return false;
    return true;
}
export function wantsAlert(status: string, preferences: Preferences) {
    return status === 'success' ? preferences.success : status === 'failed' ? preferences.failure : status === 'approval' ? preferences.approval
        : status === 'running' ? preferences.started : false;
}
export function livePayload(build: Build, timestamp: number) {
    const done = terminal(build.status);
    return { aps: { timestamp, event: done ? 'end' : 'update',
        'content-state': { status: build.status, branch: build.branch, projectName: build.projectName, updatedAt: timestamp },
        ...(done ? { 'dismissal-date': timestamp + 1800 } : { 'stale-date': timestamp + 180 }),
    } };
}
async function outbox(tx: Query, accountId: string, eventId: string | null, target: { id: string; token: string; environment: string }, kind: string, payload: unknown) {
    await tx.query('INSERT INTO outbox(id,account_id,event_id,target_id,target_kind,token,environment,payload) VALUES($1,$2,$3,$4,$5,$6,$7,$8) ON CONFLICT DO NOTHING',
        [randomUUID(), accountId, eventId, target.id, kind, target.token, target.environment, JSON.stringify(payload)]);
}
export async function saveObservations(db: Database, project: Project, connection: Connection, incoming: ProviderBuild[], leaseId?: string) {
    await db.transaction(async tx => {
        const current = await one<Project & { lease_id: string }>(tx, 'SELECT * FROM projects WHERE id=$1 FOR UPDATE', [project.id]);
        if (!current?.watched || (leaseId && current.lease_id !== leaseId)) return;
        const account = await one<{ preferences: Preferences }>(tx, 'SELECT preferences FROM accounts WHERE id=$1', [connection.account_id]);
        if (!account) return;
        const observedAt = new Date();
        for (const remote of incoming) {
            const old = await one<StoredBuild>(tx, 'SELECT * FROM builds WHERE project_id=$1 AND remote_id=$2', [project.id, remote.remoteId]);
            if (!acceptsObservation(old?.data, remote)) continue;
            const changed = !old || old.status !== remote.status;
            const { remoteId, metadata: _metadata, ...fields } = remote;
            const build: Build = { ...fields, id: old?.id ?? randomUUID(), updatedAt: changed ? observedAt.toISOString() : old.data.updatedAt };
            await tx.query('INSERT INTO builds(id,project_id,remote_id,status,data,observed_at) VALUES($1,$2,$3,$4,$5,$6) ON CONFLICT(project_id,remote_id) DO UPDATE SET status=EXCLUDED.status,data=EXCLUDED.data,observed_at=EXCLUDED.observed_at',
                [build.id, project.id, remoteId, build.status, JSON.stringify(build), observedAt]);
            let eventId: string | null = null;
            const sourceDate = remote.finishedAt ?? remote.startedAt;
            const historical = !old && sourceDate && current.baseline_at && Date.parse(sourceDate) < new Date(current.baseline_at).getTime();
            if (changed && current.baseline_at && !historical) {
                eventId = randomUUID();
                const event = { id: eventId, buildId: build.id, projectName: project.name, branch: build.branch, status: build.status, occurredAt: observedAt.toISOString() };
                await tx.query('INSERT INTO events(id,account_id,build_id,status,occurred_at,data) VALUES($1,$2,$3,$4,$5,$6)',
                    [eventId, connection.account_id, build.id, build.status, observedAt, JSON.stringify(event)]);
                if (wantsAlert(build.status, account.preferences)) {
                    const devices = await tx.query<{ id: string; token: string; environment: string }>('SELECT id,token,environment FROM devices WHERE account_id=$1', [connection.account_id]);
                    for (const device of devices.rows) await outbox(tx, connection.account_id, eventId, device, 'device', {
                        aps: { alert: { title: `${project.name}: ${build.status}`, body: build.branch }, sound: 'default', 'thread-id': project.id },
                        buildId: build.id, url: `buildnotifier://build?id=${encodeURIComponent(build.id)}`,
                    });
                }
            }
            const activities = await tx.query<{ id: string; token: string; environment: string }>('SELECT id,token,environment FROM live_activities WHERE build_id=$1 AND expires_at>now()', [build.id]);
            for (const activity of activities.rows) await outbox(tx, connection.account_id, eventId, activity, 'activity', livePayload(build, Math.floor(observedAt.getTime() / 1000)));
            // Resolve uncertain state-changing requests by observing their effect. Deployment/retry ambiguity is intentionally never automatically retried.
            await tx.query(`UPDATE actions SET status='succeeded',error=NULL WHERE build_id=$1 AND status IN ('pending','uncertain') AND
                ((kind='cancel' AND $2='canceled') OR (kind='approve' AND request->>'approvalRequestId'=ANY($3::text[])))`,
                [build.id, build.status, build.jobs.filter(job => job.status === 'success' && job.approvalRequestId).map(job => job.approvalRequestId)]);
        }
        await tx.query("UPDATE projects SET baseline_at=COALESCE(baseline_at,now()),last_polled_at=now(),next_poll_at=date_trunc('minute',now())+interval '1 minute',failure_count=0,last_error=NULL,lease_until=NULL,lease_id=NULL WHERE id=$1", [project.id]);
    });
}
export async function pollProject(db: Database, providers: ProviderClient, projectId: string) {
    const leaseId = randomUUID();
    const project = await one<Project>(db, `UPDATE projects SET lease_until=now()+interval '5 minutes',lease_id=$2
        WHERE id=$1 AND watched AND (lease_until IS NULL OR lease_until<now()) RETURNING *`, [projectId, leaseId]);
    if (!project) return;
    const connection = await one<Connection>(db, 'SELECT * FROM connections WHERE id=$1 AND NOT needs_reconnect', [project.connection_id]);
    if (!connection) return;
    try {
        const token = decrypt(connection.credential, `provider:${connection.account_id}:${connection.id}`);
        const builds = await providers.builds(project, connection, token);
        const active = await db.query<StoredBuild>("SELECT * FROM builds WHERE project_id=$1 AND status IN ('running','queued','approval') ORDER BY observed_at LIMIT 20", [project.id]);
        for (const old of active.rows) if (!builds.some(build => build.remoteId === old.remote_id)) builds.push(await providers.detail(old, project, connection, token));
        await saveObservations(db, project, connection, builds, leaseId);
    } catch (error) {
        const retry = error instanceof ProviderError ? error.retryAfter : 60;
        const delay = Math.max(retry, Math.min(3600, 60 * 2 ** Math.min(project.failure_count, 6)));
        const unauthorized = error instanceof ProviderError && [401, 403].includes(error.status);
        await db.query('UPDATE projects SET failure_count=failure_count+1,last_error=$2,next_poll_at=$3,lease_until=NULL,lease_id=NULL WHERE id=$1 AND lease_id=$4',
            [project.id, unauthorized ? 'Reconnect the provider account.' : 'Provider temporarily unavailable.', new Date(Date.now() + delay * 1000), leaseId]);
        if (unauthorized) await db.query('UPDATE connections SET needs_reconnect=true WHERE id=$1', [connection.id]);
        // Cron will schedule the next attempt according to persisted backoff.
    }
}
type Enqueue = (kind: 'poll' | 'push', id: string, key: string) => Promise<void>;
export async function dispatchPushes(db: Database, enqueue: Enqueue) {
    const minute = Math.floor(Date.now() / 60000);
    const pushes = await db.query<{ id: string }>('SELECT id FROM outbox WHERE delivered_at IS NULL AND attempts<10 AND next_attempt_at<=now() AND (lease_until IS NULL OR lease_until<now()) ORDER BY next_attempt_at LIMIT 500');
    for (const push of pushes.rows) await enqueue('push', push.id, `push:${push.id}:${minute}`);
    return pushes.rows.length;
}
export async function dispatch(db: Database, enqueue: Enqueue) {
    const minute = Math.floor(Date.now() / 60000);
    const projects = await db.query<{ id: string }>(`SELECT p.id FROM projects p JOIN connections c ON c.id=p.connection_id
        WHERE p.watched AND NOT c.needs_reconnect AND p.next_poll_at<=now() AND (p.lease_until IS NULL OR p.lease_until<now()) ORDER BY p.next_poll_at LIMIT 200`);
    for (const project of projects.rows) await enqueue('poll', project.id, `poll:${project.id}:${minute}`);
    const notifications = await dispatchPushes(db, enqueue);
    await db.query("UPDATE actions SET status='uncertain',error='Worker interrupted; verify the provider outcome before retrying.' WHERE status='pending' AND created_at<now()-interval '5 minutes'");
    await db.query("DELETE FROM actions WHERE created_at<now()-interval '30 days'");
    await db.query("DELETE FROM builds WHERE status IN ('success','failed','canceled') AND observed_at<now()-interval '30 days'");
    await db.query("DELETE FROM events WHERE occurred_at<now()-interval '30 days'");
    await db.query("DELETE FROM outbox WHERE created_at<now()-interval '30 days'");
    await db.query('DELETE FROM live_activities WHERE expires_at<now()');
    await db.query('DELETE FROM oauth_states WHERE expires_at<now()');
    await db.query('DELETE FROM consumed_apple_tokens WHERE expires_at<now()');
    await db.query('DELETE FROM sessions WHERE expires_at<now()');
    await db.query('DELETE FROM widget_tokens WHERE expires_at<now()');
    return { projects: projects.rows.length, notifications };
}
