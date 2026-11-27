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
import { ApiError, ProviderError, type Build, type Connection, type Project, type ProviderBuild } from './types.js';
import { hookProjectMatches, parseHookEvent, validSignature, type HookEvent, type HookKind } from './webhook-payload.js';

const uuid = z.string().uuid();
const hookContext = (accountId: string, id: string) => `webhook:${accountId}:${id}`;
type Watched = Project & { monitoring_mode: MonitoringMode; monitoring_since: Date };
type Hook = { id: string; kind: HookKind; secret: string | null; generation: number; last_delivery_at: Date | null; verified_at: Date | null };
type HookOwner = Watched & Pick<Connection, 'account_id' | 'credential' | 'provider' | 'scope_id' | 'label' | 'needs_reconnect'>;
type Delivery = { id: string; hook_id: string; generation: number; data: HookEvent; created_at: Date;
    next_attempt_at: Date; processed_at: Date | null; outbox_ids: string[] };
const ownerSQL = `SELECT p.*,c.account_id,c.credential,c.provider,c.scope_id,c.label,c.needs_reconnect
    FROM projects p JOIN connections c ON c.id=p.connection_id`;

function hookJSON(hook: Hook) {
    return { id: hook.id, kind: hook.kind, configured: hook.secret !== null, verified: hook.verified_at !== null,
        lastDeliveryAt: hook.last_delivery_at ? new Date(hook.last_delivery_at).toISOString() : null };
}

async function ownedProject(db: Query, accountId: string, projectId: string, lock = false) {
    const project = await one<HookOwner>(db, `${ownerSQL} WHERE p.id=$1 AND c.account_id=$2${lock ? ' FOR UPDATE OF p' : ''}`,
        [uuid.parse(projectId), accountId]);
    if (!project) throw new ApiError(404, 'not_found', 'Project not found.');
    return project;
}

async function statusFor(db: Query, project: Watched) {
    const hooks = await db.query<Hook>('SELECT * FROM webhook_hooks WHERE project_id=$1 ORDER BY kind', [project.id]);
    return { mode: project.monitoring_mode, hooks: hooks.rows.map(hookJSON) };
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

    async configure(accountId: string, projectId: string, kind: HookKind, secret?: string) {
        return this.db.transaction(async tx => {
            const project = await ownedProject(tx, accountId, projectId, true);
            if (kind === 'circleci-signal' && project.provider !== 'circleci') {
                throw new ApiError(422, 'unsupported_signal', 'Pipeline signals are available for CircleCI.');
            }
            if (secret !== undefined && (project.provider !== 'vercel' || secret.length < 16 || secret.length > 512)) {
                throw new ApiError(422, 'invalid_hook_secret', 'Enter the signing secret issued by Vercel.');
            }
            const old = await one<Hook>(tx, 'SELECT * FROM webhook_hooks WHERE project_id=$1 AND kind=$2', [projectId, kind]);
            const id = old?.id ?? randomUUID();
            const supplied = project.provider === 'circleci' ? opaqueToken() : secret;
            if (old && (!supplied || (old.secret && safeEqual(decrypt(old.secret, hookContext(accountId, id)), supplied)))) {
                return { ...hookJSON(old), secret: null };
            }
            const encrypted = supplied ? encrypt(supplied, hookContext(accountId, id)) : null;
            const hook = await one<Hook>(tx, `INSERT INTO webhook_hooks(id,project_id,kind,secret) VALUES($1,$2,$3,$4)
                ON CONFLICT(project_id,kind) DO UPDATE SET secret=EXCLUDED.secret,generation=webhook_hooks.generation+1,
                verified_at=NULL,last_delivery_at=NULL RETURNING *`, [id, projectId, kind, encrypted]);
            return { ...hookJSON(hook!), secret: project.provider === 'circleci' ? supplied! : null };
        });
    }

    async setMode(accountId: string, projectId: string, mode: MonitoringMode) {
        return this.db.transaction(async tx => {
            const project = await ownedProject(tx, accountId, projectId, true);
            if (mode === 'legacy' && !legacyPollingEnabled()) {
                throw new ApiError(409, 'legacy_monitoring_disabled', 'This workspace uses webhooks or manual refresh.');
            }
            if (mode === 'webhook') {
                const verified = await one(tx, `SELECT id FROM webhook_hooks WHERE project_id=$1 AND kind='provider' AND verified_at IS NOT NULL`, [projectId]);
                if (!verified || project.needs_reconnect) {
                    throw new ApiError(409, 'webhook_unverified', 'Verify a provider completion event before switching to webhooks.');
                }
            }
            if (project.monitoring_mode !== mode) {
                await tx.query(`UPDATE projects SET monitoring_mode=$2,monitoring_since=now(),
                    baseline_at=CASE WHEN $2='webhook' THEN COALESCE(baseline_at,now()) ELSE baseline_at END,
                    next_poll_at=now(),lease_id=NULL,lease_until=NULL WHERE id=$1`, [projectId, mode]);
            }
            return statusFor(tx, { ...project, monitoring_mode: mode });
        });
    }

    async refresh(accountId: string, projectId: string) {
        await ownedProject(this.db, accountId, projectId);
        const ids = await pollProject(this.db, this.providers, projectId, accountId);
        if (this.enqueue) await publishPushIds(ids, this.enqueue);
    }

    async receive(hookId: string, request: Request) {
        const raw = await readBody(request);
        const invalid = () => new ApiError(401, 'invalid_webhook_signature', 'The webhook signature could not be verified.');
        if (!['circleci-signature', 'x-runsnext-signature', 'x-vercel-signature'].some(header => request.headers.has(header))) throw invalid();
        const hook = await one<Hook & Pick<HookOwner, 'account_id' | 'provider' | 'name' | 'remote_id' | 'metadata'> & { project_id: string }>(this.db, `SELECT h.*,p.name,p.remote_id,p.metadata,c.account_id,c.provider
            FROM webhook_hooks h JOIN projects p ON p.id=h.project_id JOIN connections c ON c.id=p.connection_id WHERE h.id=$1`, [uuid.parse(hookId)]);
        if (!hook?.secret || !validSignature(request.headers, raw, decrypt(hook.secret, hookContext(hook.account_id, hookId)), hook.provider, hook.kind)) {
            throw invalid();
        }
        const event = parseHookEvent(raw, { ...hook, id: hook.project_id }, hook.provider, hook.kind);
        // CircleCI checks endpoint reachability before any project-scoped delivery.
        if (!event) return;
        const now = Date.now(), claimedAt = Date.parse(event.occurredAt);
        if (!Number.isFinite(claimedAt) || claimedAt < now - 30 * 86400000 || claimedAt > now + 300000) {
            throw new ApiError(400, 'invalid_webhook_time', 'The event time is outside the accepted window.');
        }
        // A completed job can arrive just before CircleCI marks the next approval ready.
        const delay = 'detailId' in event && event.expectedStatus !== 'running' ? 5 : 0;
        const delivery = await this.db.transaction(async tx => {
            if (!await one(tx, 'SELECT id FROM webhook_hooks WHERE id=$1 AND generation=$2 FOR UPDATE', [hookId, hook.generation])) throw invalid();
            const inserted = await one<Delivery>(tx, `INSERT INTO webhook_events(id,hook_id,generation,event_key,data,next_attempt_at)
                VALUES($1,$2,$3,$4,$5,now()+$6*interval '1 second') ON CONFLICT DO NOTHING RETURNING *`,
                [randomUUID(), hookId, hook.generation, event.id, JSON.stringify(event), delay]);
            if (inserted) {
                await tx.query('UPDATE webhook_hooks SET last_delivery_at=now() WHERE id=$1', [hookId]);
                return inserted;
            }
            return one<Delivery>(tx, 'SELECT * FROM webhook_events WHERE hook_id=$1 AND generation=$2 AND event_key=$3', [hookId, hook.generation, event.id]);
        });
        if (delivery && !delivery.processed_at && this.enqueue) await this.enqueue('event', delivery.id, `event:${delivery.id}`, delay);
    }

    async process(id: string) {
        const receipt = await one<Delivery & { project_id: string; kind: HookKind }>(this.db, `SELECT e.*,h.project_id,h.kind FROM webhook_events e
            JOIN webhook_hooks h ON e.hook_id=h.id AND e.generation=h.generation WHERE e.id=$1`, [id]);
        if (!receipt) return [];
        if (receipt.processed_at) return receipt.outbox_ids;
        const wait = Math.ceil((new Date(receipt.next_attempt_at).getTime() - Date.now()) / 1000);
        if (wait > 0) throw new ProviderError(503, wait);
        const original = await one<HookOwner>(this.db, `${ownerSQL} WHERE p.id=$1`, [receipt.project_id]);
        if (!original) return [];
        if (original.needs_reconnect) throw new ProviderError(503, 3600);
        const event = receipt.data;
        let build: ProviderBuild | undefined;
        const eventAt = new Date(event.occurredAt);
        let observationTime = eventAt;
        if ('build' in event) {
            build = event.build;
        } else {
            const { webhookDetail } = this.providers;
            if (!webhookDetail) throw new Error('Missing CircleCI workflow verification adapter');
            observationTime = new Date();
            try {
                const connections = new Connections(this.db, this.providers);
                const providerBuild = await connections.request({ ...original, id: original.connection_id }, access =>
                    webhookDetail.call(this.providers, event.detailId, providerProject(original), access));
                if (providerBuild.remoteId === event.detailId && (!event.expectedStatus || event.expectedStatus === providerBuild.status)) build = providerBuild;
            } catch (error) {
                if (!(error instanceof ApiError && error.code === 'wrong_webhook_project')) throw error;
            }
        }
        const outcome = await this.db.transaction(async tx => {
            const connection = await one<Connection>(tx, 'SELECT * FROM connections WHERE id=$1 FOR SHARE', [original.connection_id]);
            const project = await one<Watched>(tx, 'SELECT * FROM projects WHERE id=$1 FOR UPDATE', [original.id]);
            const delivery = await one<Delivery>(tx, `SELECT e.* FROM webhook_events e JOIN webhook_hooks h ON e.hook_id=h.id
                AND e.generation=h.generation WHERE e.id=$1 FOR UPDATE OF e,h`, [id]);
            if (!delivery) return { pushes: [] as string[], observedBuilds: [] as Build[], connection: null as Connection | null, project: null as Watched | null };
            if (delivery.processed_at) return { pushes: delivery.outbox_ids, observedBuilds: [] as Build[], connection: null as Connection | null, project: null as Watched | null };
            if (!project || !connection) return { pushes: [] as string[], observedBuilds: [] as Build[], connection: null as Connection | null, project: null as Watched | null };
            if (connection.credential !== original.credential || connection.needs_reconnect || connection.scope_id !== original.scope_id) {
                throw new ProviderError(503, 60);
            }
            const receivedAt = new Date();
            let pushes: string[] = [];
            let observedBuilds: Build[] = [];
            const monitoringSince = new Date(project.monitoring_since);
            const verified = hookProjectMatches(connection.provider, project, event.projectScope) ? build : undefined;
            if (verified && project.watched && project.monitoring_mode === 'webhook' &&
                new Date(delivery.created_at) >= monitoringSince && eventAt >= monitoringSince) {
                const notifyDevices = verified.status !== 'running' || ('detailId' in event && event.expectedStatus === 'running');
                const result = await applyObservations(tx, project, connection.account_id,
                    [{ build: { ...verified, projectName: project.name }, at: observationTime }],
                    { receivedAt, eventAt, notifyDevices, partialBuild: 'build' in event, connectionLabel: connection.label });
                pushes = result.pushIds;
                observedBuilds = result.observedBuilds;
                if (result.changed) await tx.query('UPDATE projects SET last_polled_at=now() WHERE id=$1', [project.id]);
            }
            if (verified && event.verifiesHook) await tx.query('UPDATE webhook_hooks SET verified_at=now() WHERE id=$1 AND verified_at IS NULL', [receipt.hook_id]);
            await tx.query('UPDATE webhook_events SET processed_at=now(),outbox_ids=$2 WHERE id=$1', [id, pushes]);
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

export async function cutoverReadiness(db: Query) {
    const count = await one<{ legacy: number; unverified: number }>(db, `SELECT
        (count(*) FILTER (WHERE p.monitoring_mode='legacy'))::integer AS legacy,
        (count(*) FILTER (WHERE p.monitoring_mode='webhook' AND (c.needs_reconnect OR h.verified_at IS NULL)))::integer AS unverified
        FROM projects p JOIN connections c ON c.id=p.connection_id
        LEFT JOIN webhook_hooks h ON h.project_id=p.id AND h.kind='provider' WHERE p.watched`);
    return { ready: count!.legacy === 0 && count!.unverified === 0, ...count!, legacyPollingEnabled: legacyPollingEnabled() };
}
