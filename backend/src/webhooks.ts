import { randomUUID } from 'node:crypto';
import { z } from 'zod';
import { executeArmedAutoApprovals } from './actions.js';
import { Connections, providerProject } from './connections.js';
import { decrypt, encrypt, opaqueToken, safeEqual } from './crypto.js';
import type { Enqueue } from './jobs.js';
import { legacyPollingEnabled, pollProject, type MonitoringMode } from './monitor.js';
import { applyObservations } from './observations.js';
import type { ProviderClient } from './providers/contracts.js';
import type { Database, Query } from './storage.js';
import { one } from './storage.js';
import { ApiError, ProviderError, type Build, type Connection, type Project, type Provider, type ProviderBuild } from './types.js';
import { bindBuild, hookProjectMatches, parseHookEvent, validSignature, webhookSourceKey, type HookEvent, type HookKind } from './webhook-payload.js';

const uuid = z.string().uuid();
const sourceContext = (id: string) => `webhook-source:${id}`;
type Watched = Project & { monitoring_mode: MonitoringMode; monitoring_since: Date };
type Source = {
    id: string; provider: Provider; remote_key: string; kind: HookKind; secret: string | null; secret_context: string;
    generation: number; remote_webhook_id: string | null; registered_by: string | null; registration_error: string | null;
    verified_at: Date | null; last_delivery_at: Date | null;
};
type Subscribed = Source & { switch_on_verify: boolean; subscribers: number };
type HookOwner = Watched & Pick<Connection, 'account_id' | 'credential' | 'provider' | 'scope_id' | 'label' | 'needs_reconnect'>;
type Delivery = { id: string; event_id: string; project_id: string; next_attempt_at: Date; processed_at: Date | null; outbox_ids: string[] };
type Receipt = Delivery & { data: HookEvent; received_at: Date; source_id: string; provider: Provider; kind: HookKind };
const ownerSQL = `SELECT p.*,c.account_id,c.credential,c.provider,c.scope_id,c.label,c.needs_reconnect
    FROM projects p JOIN connections c ON c.id=p.connection_id`;
const subscribedSQL = `SELECT s.*,w.switch_on_verify,
    (SELECT count(*)::integer FROM webhook_subscriptions o WHERE o.source_id=s.id) AS subscribers
    FROM webhook_subscriptions w JOIN webhook_sources s ON s.id=w.source_id`;
const connectionOf = (owner: HookOwner): Connection => ({ id: owner.connection_id, account_id: owner.account_id, provider: owner.provider,
    label: owner.label, credential: owner.credential, scope_id: owner.scope_id, needs_reconnect: owner.needs_reconnect });

// shared says only that another project subscribes, never whose.
function hookJSON(hook: Subscribed) {
    return { id: hook.id, kind: hook.kind, configured: hook.secret !== null, verified: hook.verified_at !== null,
        lastDeliveryAt: hook.last_delivery_at ? new Date(hook.last_delivery_at).toISOString() : null,
        automatic: hook.remote_webhook_id !== null, pending: hook.switch_on_verify, shared: hook.subscribers > 1,
        setupError: hook.registration_error };
}

const providerName = (provider: Provider) => provider === 'circleci' ? 'CircleCI' : 'Vercel';
// The apps show this message beside the manual setup steps.
export function setupRequired(message: string) { return new ApiError(409, 'webhook_setup_required', message); }

async function ownedProject(db: Query, accountId: string, projectId: string, lock = false) {
    const project = await one<HookOwner>(db, `${ownerSQL} WHERE p.id=$1 AND c.account_id=$2${lock ? ' FOR UPDATE OF p' : ''}`,
        [uuid.parse(projectId), accountId]);
    if (!project) throw new ApiError(404, 'not_found', 'Project not found.');
    return project;
}

async function statusFor(db: Query, project: Watched) {
    const hooks = await db.query<Subscribed>(`${subscribedSQL} WHERE w.project_id=$1 ORDER BY s.kind`, [project.id]);
    const provider = hooks.rows.find(hook => hook.kind === 'provider');
    return { mode: project.monitoring_mode, pending: provider?.switch_on_verify ?? false, hooks: hooks.rows.map(hookJSON) };
}

// Find or create the shared source and lock it. Locks go source first, then project, everywhere.
async function lockSource(tx: Query, provider: Provider, key: string, kind: HookKind): Promise<Source | undefined>;
async function lockSource(tx: Query, provider: Provider, key: string, kind: HookKind, create: true): Promise<Source & { created: boolean }>;
async function lockSource(tx: Query, provider: Provider, key: string, kind: HookKind, create = false) {
    const find = () => one<Source>(tx, 'SELECT * FROM webhook_sources WHERE provider=$1 AND remote_key=$2 AND kind=$3 FOR UPDATE', [provider, key, kind]);
    const found = await find();
    if (found || !create) return found && { ...found, created: false };
    const id = randomUUID();
    await tx.query(`INSERT INTO webhook_sources(id,provider,remote_key,kind,secret_context) VALUES($1,$2,$3,$4,$5)
        ON CONFLICT DO NOTHING`, [id, provider, key, kind, sourceContext(id)]);
    const source = (await find())!;
    return { ...source, created: source.id === id };
}

// A project holds one subscription per kind. Returns the source it left, if its key changed.
// Asking to switch on verification sets the flag; the manual path never clears a pending switch.
async function subscribe(tx: Query, projectId: string, source: Source, switchOnVerify: boolean) {
    const left = await tx.query<{ source_id: string }>('DELETE FROM webhook_subscriptions WHERE project_id=$1 AND kind=$2 AND source_id<>$3 RETURNING source_id',
        [projectId, source.kind, source.id]);
    await tx.query(`INSERT INTO webhook_subscriptions(project_id,source_id,kind,switch_on_verify) VALUES($1,$2,$3,$4)
        ON CONFLICT(project_id,source_id) DO UPDATE SET switch_on_verify=webhook_subscriptions.switch_on_verify OR EXCLUDED.switch_on_verify`,
        [projectId, source.id, source.kind, switchOnVerify]);
    return left.rows.map(row => row.source_id);
}

async function switchToWebhooks(tx: Query, projectIds: string[]) {
    await tx.query(`UPDATE projects SET monitoring_mode='webhook',monitoring_since=now(),baseline_at=COALESCE(baseline_at,now()),
        next_poll_at=now(),lease_id=NULL,lease_until=NULL WHERE id=ANY($1::uuid[]) AND monitoring_mode<>'webhook'`, [projectIds]);
}

async function readBody(request: Request): Promise<Uint8Array> {
    const max = 32768;
    const reader = request.body?.getReader();
    if (!reader) return new Uint8Array();
    const chunks: Uint8Array[] = [];
    let size = 0;
    for (;;) {
        const part = await reader.read();
        if (part.done) return Buffer.concat(chunks, size);
        size += part.value.byteLength;
        if (size > max) {
            await reader.cancel();
            throw new ApiError(413, 'body_too_large', 'The webhook body is too large.');
        }
        chunks.push(part.value);
    }
}

export class Webhooks {
    constructor(private db: Database, private providers: ProviderClient, private enqueue?: Enqueue) {}

    async get(accountId: string, projectId: string) { return statusFor(this.db, await ownedProject(this.db, accountId, projectId)); }

    // The manual path: subscribe to the shared source and hand out a signing secret only when this call made one.
    async configure(accountId: string, projectId: string, kind: HookKind, secret?: string) {
        const found = await ownedProject(this.db, accountId, projectId);
        if (kind === 'circleci-signal' && found.provider !== 'circleci') {
            throw new ApiError(422, 'unsupported_signal', 'Pipeline signals are available for CircleCI.');
        }
        if (secret !== undefined && (found.provider !== 'vercel' || secret.length < 16 || secret.length > 512)) {
            throw new ApiError(422, 'invalid_hook_secret', 'Enter the signing secret issued by Vercel.');
        }
        const result = await this.db.transaction(async tx => {
            const source = await lockSource(tx, found.provider, webhookSourceKey(found.provider, found), kind, true);
            const project = await ownedProject(tx, accountId, projectId, true);
            const left = await subscribe(tx, project.id, source, false);
            // Rotating a source that works, or one runsnext registered, would break every other subscriber.
            const rotatable = source.verified_at === null && source.remote_webhook_id === null;
            const supplied = project.provider === 'circleci' ? opaqueToken() : secret;
            const unchanged = source.secret && supplied && safeEqual(decrypt(source.secret, source.secret_context), supplied);
            if (!supplied || !rotatable || unchanged) {
                const hook = (await one<Subscribed>(tx, `${subscribedSQL} WHERE w.project_id=$1 AND s.id=$2`, [project.id, source.id]))!;
                return { left, hook: { ...hookJSON(hook), secret: null, ...(source.created ? {} : { shared: true }) } };
            }
            await tx.query(`UPDATE webhook_sources SET secret=$2,secret_context=$3,
                generation=CASE WHEN secret IS NULL THEN generation ELSE generation+1 END,
                verified_at=NULL,last_delivery_at=NULL WHERE id=$1`, [source.id, encrypt(supplied, sourceContext(source.id)), sourceContext(source.id)]);
            const hook = (await one<Subscribed>(tx, `${subscribedSQL} WHERE w.project_id=$1 AND s.id=$2`, [project.id, source.id]))!;
            return { left, hook: { ...hookJSON(hook), secret: project.provider === 'circleci' ? supplied : null } };
        });
        await this.release(result.left);
        return result.hook;
    }

    async setMode(accountId: string, projectId: string, mode: MonitoringMode) {
        if (mode === 'legacy' && !legacyPollingEnabled()) {
            throw new ApiError(409, 'legacy_monitoring_disabled', 'This workspace uses webhooks or manual refresh.');
        }
        const found = await ownedProject(this.db, accountId, projectId);
        if (mode === 'webhook') return this.useWebhooks(accountId, found);
        const result = await this.db.transaction(async tx => {
            const project = await ownedProject(tx, accountId, projectId, true);
            if (project.monitoring_mode !== mode) {
                await tx.query(`UPDATE projects SET monitoring_mode=$2,monitoring_since=now(),
                    next_poll_at=now(),lease_id=NULL,lease_until=NULL WHERE id=$1`, [projectId, mode]);
            }
            const left = await tx.query<{ source_id: string }>('DELETE FROM webhook_subscriptions WHERE project_id=$1 RETURNING source_id', [project.id]);
            return { left: left.rows.map(row => row.source_id), status: await statusFor(tx, { ...project, monitoring_mode: mode }) };
        });
        await this.release(result.left);
        return result.status;
    }

    // Webhooks for one project. A verified source (perhaps a teammate's) switches at once. A source still waiting for
    // its first delivery subscribes with a pending switch, and polling carries on until that delivery verifies it.
    private async useWebhooks(accountId: string, found: HookOwner) {
        if (found.needs_reconnect) throw new ApiError(409, 'provider_reconnect', 'Reconnect the provider account before switching to webhooks.');
        const result = await this.db.transaction(async tx => {
            const source = await lockSource(tx, found.provider, webhookSourceKey(found.provider, found), 'provider');
            const project = await ownedProject(tx, accountId, found.id, true);
            if (source?.verified_at) {
                const left = await subscribe(tx, project.id, source, false);
                await switchToWebhooks(tx, [project.id]);
                return { left, status: await statusFor(tx, { ...project, monitoring_mode: 'webhook' }) };
            }
            if (source && (source.secret !== null || source.remote_webhook_id !== null)) {
                const left = await subscribe(tx, project.id, source, project.monitoring_mode !== 'webhook');
                return { left, status: await statusFor(tx, project) };
            }
            return null;
        });
        if (!result) throw setupRequired(`runsnext cannot add a ${providerName(found.provider)} webhook to this project yet. Set it up by hand instead.`);
        await this.release(result.left);
        return result.status;
    }

    async refresh(accountId: string, projectId: string) {
        await ownedProject(this.db, accountId, projectId);
        const ids = await pollProject(this.db, this.providers, projectId, accountId);
        if (this.enqueue) await publishPushIds(ids, this.enqueue);
    }

    // Unwatching a project drops its subscriptions; a source nobody subscribes to is released.
    async releaseProject(accountId: string, projectId: string) {
        const left = await this.db.query<{ source_id: string }>(`DELETE FROM webhook_subscriptions w USING projects p JOIN connections c ON c.id=p.connection_id
            WHERE w.project_id=p.id AND p.id=$1 AND c.account_id=$2 RETURNING w.source_id`, [uuid.parse(projectId), accountId]);
        await this.release(left.rows.map(row => row.source_id));
    }

    // Unwatching released the subscription. A project rewatched in webhook mode rejoins its verified source,
    // or falls back to polling (manual refresh once legacy polling is off) until someone sets webhooks up again.
    async rewatched(accountId: string, projectId: string) {
        const found = await ownedProject(this.db, accountId, projectId);
        if (!found.watched || found.monitoring_mode !== 'webhook') return;
        const left = await this.db.transaction(async tx => {
            const source = await lockSource(tx, found.provider, webhookSourceKey(found.provider, found), 'provider');
            const project = await ownedProject(tx, accountId, projectId, true);
            if (!project.watched || project.monitoring_mode !== 'webhook') return [];
            if (source?.verified_at) return subscribe(tx, project.id, source, false);
            if (await one(tx, "SELECT 1 FROM webhook_subscriptions WHERE project_id=$1 AND kind='provider'", [project.id])) return [];
            await tx.query(`UPDATE projects SET monitoring_mode=$2,monitoring_since=now(),next_poll_at=now(),lease_id=NULL,lease_until=NULL
                WHERE id=$1`, [project.id, legacyPollingEnabled() ? 'legacy' : 'manual']);
            return [];
        });
        await this.release(left);
    }

    // Run before a connection or account is deleted, while its token can still remove what it registered.
    async releaseConnections(accountId: string, connectionId?: string) {
        const left = await this.db.query<{ source_id: string }>(`DELETE FROM webhook_subscriptions w USING projects p JOIN connections c ON c.id=p.connection_id
            WHERE w.project_id=p.id AND c.account_id=$1 AND ($2::uuid IS NULL OR c.id=$2) RETURNING w.source_id`, [accountId, connectionId ?? null]);
        await this.release(left.rows.map(row => row.source_id));
    }

    private async release(sourceIds: string[]) {
        for (const id of new Set(sourceIds)) {
            await this.db.query(`DELETE FROM webhook_sources s WHERE id=$1
                AND NOT EXISTS(SELECT 1 FROM webhook_subscriptions w WHERE w.source_id=s.id)`, [id]);
        }
    }

    async receive(sourceId: string, request: Request) {
        const raw = await readBody(request);
        const invalid = () => new ApiError(401, 'invalid_webhook_signature', 'The webhook signature could not be verified.');
        if (!['circleci-signature', 'x-runsnext-signature', 'x-vercel-signature'].some(header => request.headers.has(header))) throw invalid();
        const source = await one<Source>(this.db, 'SELECT * FROM webhook_sources WHERE id=$1', [uuid.parse(sourceId)]);
        if (!source?.secret || !validSignature(request.headers, raw, decrypt(source.secret, source.secret_context), source.provider, source.kind)) {
            throw invalid();
        }
        const event = parseHookEvent(raw, source);
        // CircleCI checks endpoint reachability before any project-scoped delivery.
        if (!event) return;
        const now = Date.now(), claimedAt = Date.parse(event.occurredAt);
        if (!Number.isFinite(claimedAt) || claimedAt < now - 30 * 86400000 || claimedAt > now + 300000) {
            throw new ApiError(400, 'invalid_webhook_time', 'The event time is outside the accepted window.');
        }
        // A completed job can arrive just before CircleCI marks the next approval ready.
        const delay = 'detailId' in event && event.expectedStatus !== 'running' ? 5 : 0;
        const deliveries = await this.db.transaction(async tx => {
            if (!await one(tx, 'SELECT id FROM webhook_sources WHERE id=$1 AND generation=$2 FOR NO KEY UPDATE', [source.id, source.generation])) throw invalid();
            const inserted = await one<{ id: string }>(tx, `INSERT INTO webhook_events(id,source_id,generation,event_key,data)
                VALUES($1,$2,$3,$4,$5) ON CONFLICT DO NOTHING RETURNING id`,
                [randomUUID(), source.id, source.generation, event.id, JSON.stringify(event)]);
            if (inserted) {
                await tx.query('UPDATE webhook_sources SET last_delivery_at=now() WHERE id=$1', [source.id]);
                // Snapshot the subscribers now: one delivery per watched project, pending switches included.
                return (await tx.query<{ id: string }>(`INSERT INTO webhook_deliveries(id,event_id,project_id,next_attempt_at)
                    SELECT gen_random_uuid(),$1,w.project_id,now()+$3*interval '1 second'
                    FROM webhook_subscriptions w JOIN projects p ON p.id=w.project_id WHERE w.source_id=$2 AND p.watched
                    ORDER BY w.project_id RETURNING id`, [inserted.id, source.id, delay])).rows;
            }
            return (await tx.query<{ id: string }>(`SELECT d.id FROM webhook_deliveries d JOIN webhook_events e ON e.id=d.event_id
                WHERE e.source_id=$1 AND e.generation=$2 AND e.event_key=$3 AND d.processed_at IS NULL ORDER BY d.project_id`,
                [source.id, source.generation, event.id])).rows;
        });
        if (this.enqueue) for (const delivery of deliveries) await this.enqueue('event', delivery.id, `event:${delivery.id}`, delay);
    }

    // Reads the run with this project's own credential. Null means this account cannot see it.
    private async confirmRun(owner: HookOwner, event: HookEvent): Promise<{ build: ProviderBuild; at: Date } | null> {
        const connections = new Connections(this.db, this.providers), project = providerProject(owner);
        const remoteId = 'build' in event ? event.build.remoteId : event.detailId;
        try {
            if (owner.provider === 'vercel') {
                await connections.request(connectionOf(owner), access => this.providers.detail(remoteId, project, access), true);
                return 'build' in event ? { build: bindBuild(event.build, owner), at: new Date(event.occurredAt) } : null;
            }
            const { webhookDetail } = this.providers;
            if (!webhookDetail) throw new Error('Missing CircleCI workflow verification adapter');
            const detail = await connections.request(connectionOf(owner), access => webhookDetail.call(this.providers, remoteId, project, access), true);
            if (detail.remoteId !== remoteId) return null;
            // A completion read straight after the event can still show the workflow running; the payload's outcome is final.
            if ('build' in event) return { build: bindBuild(event.build, owner), at: new Date(event.occurredAt) };
            return !event.expectedStatus || event.expectedStatus === detail.status ? { build: detail, at: new Date() } : null;
        } catch (error) {
            if (error instanceof ApiError && error.code === 'wrong_webhook_project') return null;
            if (error instanceof ProviderError && (error.status === 403 || error.status === 404)) return null;
            throw error;
        }
    }

    async process(id: string) {
        const receipt = await one<Receipt>(this.db, `SELECT d.*,e.data,e.created_at AS received_at,e.source_id,s.provider,s.kind
            FROM webhook_deliveries d JOIN webhook_events e ON e.id=d.event_id
            JOIN webhook_sources s ON s.id=e.source_id AND s.generation=e.generation WHERE d.id=$1`, [uuid.parse(id)]);
        if (!receipt) return [];
        if (receipt.processed_at) return receipt.outbox_ids;
        const wait = Math.ceil((new Date(receipt.next_attempt_at).getTime() - Date.now()) / 1000);
        if (wait > 0) throw new ProviderError(503, wait);
        const original = await one<HookOwner>(this.db, `${ownerSQL} WHERE p.id=$1`, [receipt.project_id]);
        if (!original) return [];
        if (original.needs_reconnect) throw new ProviderError(503, 3600);
        const event = receipt.data, eventAt = new Date(event.occurredAt);
        // A Vercel team or CircleCI slug that differs for this project skips only this delivery.
        const confirmed = original.provider === receipt.provider && hookProjectMatches(original.provider, original, event.projectScope)
            ? await this.confirmRun(original, event) : null;
        const verifying = confirmed !== null && event.verifiesHook;
        const empty = { pushes: [] as string[], observedBuilds: [] as Build[], connection: null as Connection | null, project: null as Watched | null };
        const outcome = await this.db.transaction(async tx => {
            await tx.query(`SELECT id FROM webhook_sources WHERE id=$1 ${verifying ? 'FOR NO KEY UPDATE' : 'FOR SHARE'}`, [receipt.source_id]);
            const connection = await one<Connection>(tx, 'SELECT * FROM connections WHERE id=$1 FOR SHARE', [original.connection_id]);
            const project = await one<Watched>(tx, 'SELECT * FROM projects WHERE id=$1 FOR UPDATE', [original.id]);
            const delivery = await one<Delivery>(tx, `SELECT d.* FROM webhook_deliveries d JOIN webhook_events e ON e.id=d.event_id
                JOIN webhook_sources s ON s.id=e.source_id AND s.generation=e.generation WHERE d.id=$1 FOR UPDATE OF d`, [id]);
            if (!delivery) return empty;
            if (delivery.processed_at) return { ...empty, pushes: delivery.outbox_ids };
            if (!project || !connection) return empty;
            if (connection.credential !== original.credential || connection.needs_reconnect || connection.scope_id !== original.scope_id) {
                throw new ProviderError(503, 60);
            }
            const receivedAt = new Date();
            let pushes: string[] = [];
            let observedBuilds: Build[] = [];
            const monitoringSince = new Date(project.monitoring_since);
            const verified = confirmed && hookProjectMatches(connection.provider, project, event.projectScope) ? confirmed : undefined;
            if (verified && project.watched && project.monitoring_mode === 'webhook' &&
                new Date(receipt.received_at) >= monitoringSince && eventAt >= monitoringSince) {
                const notifyDevices = verified.build.status !== 'running' || ('detailId' in event && event.expectedStatus === 'running');
                const result = await applyObservations(tx, project, connection.account_id,
                    [{ build: { ...verified.build, projectId: project.id, projectName: project.name }, at: verified.at }],
                    { receivedAt, eventAt, notifyDevices, partialBuild: 'build' in event, connectionLabel: connection.label });
                pushes = result.pushIds;
                observedBuilds = result.observedBuilds;
                if (result.changed) await tx.query('UPDATE projects SET last_polled_at=now() WHERE id=$1', [project.id]);
            }
            if (verified && event.verifiesHook) {
                await tx.query('UPDATE webhook_sources SET verified_at=now() WHERE id=$1 AND verified_at IS NULL', [receipt.source_id]);
                // Every project waiting on this source switches now. This event predates their switch, so it is not applied to them.
                const waiting = await tx.query<{ id: string }>(`SELECT p.id FROM webhook_subscriptions w JOIN projects p ON p.id=w.project_id
                    JOIN connections c ON c.id=p.connection_id
                    WHERE w.source_id=$1 AND w.switch_on_verify AND p.watched AND NOT c.needs_reconnect ORDER BY p.id FOR UPDATE OF p`, [receipt.source_id]);
                const ids = waiting.rows.map(row => row.id);
                if (ids.length) {
                    await switchToWebhooks(tx, ids);
                    await tx.query('UPDATE webhook_subscriptions SET switch_on_verify=false WHERE source_id=$1 AND project_id=ANY($2::uuid[])', [receipt.source_id, ids]);
                }
            }
            await tx.query('UPDATE webhook_deliveries SET processed_at=now(),outbox_ids=$2 WHERE id=$1', [id, pushes]);
            return { pushes, observedBuilds, connection, project };
        });
        if (outcome.connection && outcome.project && outcome.observedBuilds.length) {
            const connections = new Connections(this.db, this.providers);
            const autoPushes = await executeArmedAutoApprovals(this.db, connections, this.providers, outcome.connection.account_id, outcome.project, outcome.connection, outcome.observedBuilds);
            return [...outcome.pushes, ...autoPushes];
        }
        return outcome.pushes;
    }
}

export async function publishPushIds(ids: string[], enqueue: Enqueue) {
    const bucket = Math.floor(Date.now() / 60000);
    for (const id of ids) await enqueue('push', id, `push:${id}:${bucket}`);
}

// legacy counts every polled project; pending is the part of it already waiting for its source's first delivery.
export async function cutoverReadiness(db: Query) {
    const count = await one<{ legacy: number; pending: number; unverified: number }>(db, `SELECT
        (count(*) FILTER (WHERE p.monitoring_mode='legacy'))::integer AS legacy,
        (count(*) FILTER (WHERE p.monitoring_mode='legacy' AND w.switch_on_verify))::integer AS pending,
        (count(*) FILTER (WHERE p.monitoring_mode='webhook' AND (c.needs_reconnect OR s.verified_at IS NULL)))::integer AS unverified
        FROM projects p JOIN connections c ON c.id=p.connection_id
        LEFT JOIN webhook_subscriptions w ON w.project_id=p.id AND w.kind='provider'
        LEFT JOIN webhook_sources s ON s.id=w.source_id WHERE p.watched`);
    return { ready: count!.legacy === 0 && count!.unverified === 0, ...count!, legacyPollingEnabled: legacyPollingEnabled() };
}
