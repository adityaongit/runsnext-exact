import { randomUUID } from 'node:crypto';
import type { Database } from './storage.js';
import { one } from './storage.js';
import { Connections, providerProject } from './connections.js';
import { reconcileActions } from './actions.js';
import { notifyBuild } from './notifications.js';
import { activeStatuses, ProviderError, terminal, type Build, type Connection, type Preferences, type Project, type ProviderBuild, type StoredBuild } from './types.js';
import type { ProviderClient } from './providers/contracts.js';

export const pollPolicy = { leaseSeconds: 300, deadlineMilliseconds: 240000 } as const;

export function acceptsObservation(previous: Build | undefined, next: ProviderBuild) {
    if (!previous) return true;
    if (terminal(previous.status) && !terminal(next.status)) return false;
    // Provider timestamps have coarse granularity; equal timestamps may still carry status changes.
    if (terminal(previous.status) && terminal(next.status) && previous.status !== next.status && next.finishedAt && previous.finishedAt
        && Date.parse(next.finishedAt) <= Date.parse(previous.finishedAt)) return false;
    return true;
}
async function saveObservations(db: Database, project: Project, connection: Connection, incoming: ProviderBuild[], leaseId: string) {
    await db.transaction(async tx => {
        const current = await one<Project & { lease_id: string }>(tx, 'SELECT * FROM projects WHERE id=$1 FOR UPDATE', [project.id]);
        if (!current?.watched || current.lease_id !== leaseId) return;
        const account = await one<{ preferences: Preferences }>(tx, 'SELECT preferences FROM accounts WHERE id=$1', [connection.account_id]);
        if (!account) return;
        const observedAt = new Date();
        for (const remote of incoming) {
            const old = await one<StoredBuild>(tx, 'SELECT * FROM builds WHERE project_id=$1 AND remote_id=$2', [project.id, remote.remoteId]);
            if (!acceptsObservation(old?.data, remote)) continue;
            const changed = !old || old.status !== remote.status;
            const { remoteId, ...fields } = remote;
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
            }
            await notifyBuild(tx, build, connection.account_id, eventId, account.preferences, observedAt);
            await reconcileActions(tx, build);
        }
        await tx.query("UPDATE projects SET baseline_at=COALESCE(baseline_at,now()),last_polled_at=now(),next_poll_at=date_trunc('minute',now())+interval '1 minute',failure_count=0,last_error=NULL,lease_until=NULL,lease_id=NULL WHERE id=$1", [project.id]);
    });
}
export async function pollProject(db: Database, providers: ProviderClient, projectId: string) {
    const leaseId = randomUUID();
    const connections = new Connections(db, providers);
    const project = await one<Project>(db, `UPDATE projects SET lease_until=now()+$3*interval '1 second',lease_id=$2
        WHERE id=$1 AND watched AND (lease_until IS NULL OR lease_until<now())
        AND EXISTS(SELECT 1 FROM connections c WHERE c.id=projects.connection_id AND NOT c.needs_reconnect) RETURNING *`, [projectId, leaseId, pollPolicy.leaseSeconds]);
    if (!project) return;
    const connection = await one<Connection>(db, 'SELECT * FROM connections WHERE id=$1 AND NOT needs_reconnect', [project.connection_id]);
    if (!connection) {
        await db.query('UPDATE projects SET lease_until=NULL,lease_id=NULL WHERE id=$1 AND lease_id=$2', [project.id, leaseId]);
        return;
    }
    try {
        const builds = await connections.request(connection, async access => {
            const projectContext = providerProject(project);
            const builds = await providers.builds(projectContext, access);
            const active = await db.query<StoredBuild>('SELECT * FROM builds WHERE project_id=$1 AND status=ANY($2::text[]) ORDER BY observed_at LIMIT 20', [project.id, activeStatuses]);
            for (const old of active.rows) {
                if (!builds.some(build => build.remoteId === old.remote_id)) builds.push(await providers.detail(old.remote_id, projectContext, access));
            }
            return builds;
        });
        await saveObservations(db, project, connection, builds, leaseId);
    } catch (error) {
        const retry = error instanceof ProviderError ? error.retryAfter : 60;
        const delay = Math.max(retry, Math.min(3600, 60 * 2 ** Math.min(project.failure_count, 6)));
        const unauthorized = error instanceof ProviderError && error.requiresReconnect;
        await db.transaction(async tx => {
            const current = await one<{ credential: string }>(tx, 'SELECT credential FROM connections WHERE id=$1 FOR SHARE', [connection.id]);
            if (current?.credential === connection.credential) {
                await tx.query('UPDATE projects SET failure_count=failure_count+1,last_error=$2,next_poll_at=$3,lease_until=NULL,lease_id=NULL WHERE id=$1 AND lease_id=$4',
                    [project.id, unauthorized ? 'Reconnect the provider account.' : 'Provider temporarily unavailable.', new Date(Date.now() + delay * 1000), leaseId]);
            } else {
                await tx.query('UPDATE projects SET lease_until=NULL,lease_id=NULL WHERE id=$1 AND lease_id=$2', [project.id, leaseId]);
            }
        });
    }
}
