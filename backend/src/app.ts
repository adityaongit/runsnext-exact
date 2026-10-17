import { randomUUID } from 'node:crypto';
import { Hono, type Context } from 'hono';
import { bodyLimit } from 'hono/body-limit';
import { z } from 'zod';
import type { Database } from './db.js';
import { one } from './db.js';
import { authenticate, deleteAccount, exchangeAppleCode, login, refresh, verifyApple } from './auth.js';
import { decrypt, encrypt, hash, opaqueToken, required } from './crypto.js';
import { HTTPProviders, type ProviderClient } from './providers.js';
import { ApiError, ProviderError, type Build, type Connection, type Preferences, type Project, type Provider, type StoredBuild } from './types.js';

type Env = { Variables: { accountId: string } };
const UUID = z.string().uuid();
const providerSchema = z.enum(['circleci', 'vercel']);
const preferencesSchema = z.object({ success: z.boolean(), failure: z.boolean(), approval: z.boolean(), started: z.boolean() }).strict();
const registrationSchema = z.object({ token: z.string().regex(/^[0-9a-f]{32,512}$/i), environment: z.enum(['sandbox', 'production']) });
function id(value: string) { return UUID.parse(value); }
async function json<T>(c: Context, schema: z.ZodType<T>): Promise<T> {
    try { return schema.parse(await c.req.json()); }
    catch { throw new ApiError(400, 'invalid_request', 'The request is incomplete or invalid.'); }
}
const connectionJSON = (c: Connection) => ({ id: c.id, provider: c.provider, label: c.label, needsReconnect: c.needs_reconnect });
function projectJSON(p: Project, provider: Provider) { return { id: p.id, connectionId: p.connection_id, provider, name: p.name, repository: p.repository, isWatched: p.watched }; }
async function ownedConnection(db: Database, accountId: string, connectionId: string) {
    const connection = await one<Connection>(db, 'SELECT * FROM connections WHERE id=$1 AND account_id=$2', [id(connectionId), accountId]);
    if (!connection) throw new ApiError(404, 'not_found', 'Connection not found.');
    return connection;
}
async function ownedProject(db: Database, accountId: string, projectId: string) {
    const project = await one<Project>(db, 'SELECT p.* FROM projects p JOIN connections c ON c.id=p.connection_id WHERE p.id=$1 AND c.account_id=$2', [id(projectId), accountId]);
    if (!project) throw new ApiError(404, 'not_found', 'Project not found.');
    return { project, connection: await ownedConnection(db, accountId, project.connection_id) };
}
async function ownedBuild(db: Database, accountId: string, buildId: string) {
    const build = await one<StoredBuild>(db, 'SELECT b.* FROM builds b JOIN projects p ON p.id=b.project_id JOIN connections c ON c.id=p.connection_id WHERE b.id=$1 AND c.account_id=$2', [id(buildId), accountId]);
    if (!build) throw new ApiError(404, 'not_found', 'Build not found.');
    return { build, ...await ownedProject(db, accountId, build.project_id) };
}
const credential = (connection: Connection) => decrypt(connection.credential, `provider:${connection.account_id}:${connection.id}`);
export interface AppDependencies {
    db: Database; providers?: ProviderClient;
    verifyIdentity?: typeof verifyApple; exchangeCode?: typeof exchangeAppleCode;
    revokeApple?: (token: string) => Promise<void>;
    oauthExchange?: (code: string) => Promise<{ access_token: string; team_id?: string }>;
}
export function createApp(deps: AppDependencies) {
    const { db } = deps;
    const providers = deps.providers ?? new HTTPProviders();
    const app = new Hono<Env>();
    app.use('*', bodyLimit({ maxSize: 32768, onError: c => c.json({ error: { code: 'body_too_large', message: 'Request is too large.' } }, 413) }));
    app.use('*', async (c, next) => { c.header('Cache-Control', 'no-store'); await next(); });
    app.onError((error, c) => {
        if (error instanceof ApiError) return c.json({ error: { code: error.code, message: error.message } }, error.status as 400);
        if (error instanceof z.ZodError) return c.json({ error: { code: 'invalid_request', message: 'Invalid identifier or request.' } }, 400);
        if (error instanceof ProviderError) return c.json({ error: { code: error.status === 401 || error.status === 403 ? 'provider_reconnect' : 'provider_unavailable', message: error.status === 401 || error.status === 403 ? 'Reconnect your provider account.' : 'The provider is temporarily unavailable.' } }, error.status === 429 ? 429 : 502);
        // Do not log provider payloads, credentials, authorization headers, or SQL parameters.
        console.error('request_failed', { path: c.req.path, kind: error.name });
        return c.json({ error: { code: 'internal_error', message: 'The request could not be completed. Try again.' } }, 500);
    });
    app.notFound(c => c.json({ error: { code: 'not_found', message: 'Endpoint not found.' } }, 404));
    app.get('/health', c => c.json({ status: 'ok' }));
    app.post('/v1/auth/apple', async c => {
        const input = await json(c, z.object({ identityToken: z.string().min(1).max(16000), nonce: z.string().min(16).max(256), authorizationCode: z.string().max(4000).optional() }));
        let identity: Awaited<ReturnType<typeof verifyApple>>;
        try { identity = await (deps.verifyIdentity ?? verifyApple)(input.identityToken, input.nonce); }
        catch { throw new ApiError(401, 'invalid_identity', 'Please sign in with Apple again.'); }
        const appleRefresh = input.authorizationCode ? await (deps.exchangeCode ?? exchangeAppleCode)(input.authorizationCode, identity.subject, input.nonce) : undefined;
        return c.json(await login(db, input.identityToken, identity, appleRefresh));
    });
    app.post('/v1/auth/refresh', async c => {
        const input = await json(c, z.object({ refreshToken: z.string().min(32).max(256) }));
        return c.json(await refresh(db, input.refreshToken));
    });
    app.post('/v1/auth/logout', async c => {
        const input = await json(c, z.object({ refreshToken: z.string().min(32).max(256) }));
        await db.query('UPDATE sessions SET revoked_at=now() WHERE refresh_hash=$1', [hash(input.refreshToken)]);
        return c.body(null, 204);
    });
    // Callback intentionally has no bearer auth; a single-use state binds it to the initiating account.
    app.get('/v1/connections/vercel/oauth/callback', async c => {
        const state = z.string().min(32).max(256).parse(c.req.query('state'));
        const owner = await one<{ account_id: string }>(db, 'DELETE FROM oauth_states WHERE hash=$1 AND expires_at>now() RETURNING account_id', [hash(state)]);
        if (!owner) throw new ApiError(400, 'invalid_oauth_state', 'This connection link expired. Start again in the app.');
        if (c.req.query('error')) return c.redirect('buildnotifier://oauth/complete?error=cancelled');
        const code = z.string().min(1).max(4000).parse(c.req.query('code'));
        const exchange = deps.oauthExchange ?? (async (authorizationCode: string) => {
            const response = await fetch('https://api.vercel.com/v2/oauth/access_token', { method: 'POST',
                body: new URLSearchParams({ client_id: required('VERCEL_INTEGRATION_CLIENT_ID'), client_secret: required('VERCEL_INTEGRATION_CLIENT_SECRET'),
                    code: authorizationCode, redirect_uri: `${required('PUBLIC_BASE_URL')}/v1/connections/vercel/oauth/callback` }), signal: AbortSignal.timeout(15000) });
            if (!response.ok) throw new ApiError(502, 'oauth_failed', 'Vercel connection could not be completed.');
            return await response.json() as { access_token: string; team_id?: string };
        });
        const result = await exchange(code);
        if (!result.access_token) throw new ApiError(502, 'oauth_failed', 'Vercel did not provide an access token.');
        await addConnection(owner.account_id, 'vercel', result.access_token, result.team_id);
        return c.redirect('buildnotifier://oauth/complete');
    });
    app.get('/v1/widgets/summary', async c => {
        const token = c.req.header('Authorization')?.replace(/^Bearer /, '') ?? '';
        const owner = await one<{ account_id: string }>(db, 'SELECT account_id FROM widget_tokens WHERE token_hash=$1 AND expires_at>now()', [hash(token)]);
        if (!owner) throw new ApiError(401, 'widget_session_expired', 'Open the app to refresh this widget.');
        return c.json(await repositories(owner.account_id));
    });
    app.use('/v1/*', async (c, next) => {
        const bearer = c.req.header('Authorization');
        if (!bearer?.startsWith('Bearer ')) throw new ApiError(401, 'unauthenticated', 'Please sign in.');
        c.set('accountId', await authenticate(db, bearer.slice(7)));
        await next();
    });
    async function addConnection(accountId: string, provider: Provider, token: string, scope?: string) {
        const label = await providers.validate(provider, token, scope);
        const connectionId = randomUUID();
        const connection = await one<Connection>(db, 'INSERT INTO connections(id,account_id,provider,label,credential,scope_id) VALUES($1,$2,$3,$4,$5,$6) RETURNING *',
            [connectionId, accountId, provider, label, encrypt(token, `provider:${accountId}:${connectionId}`), scope ?? null]);
        return connectionJSON(connection!);
    }
    app.post('/v1/widgets/token', async c => {
        const input = await json(c, z.object({ deviceId: z.string().min(1).max(128) }));
        const token = opaqueToken();
        await db.query(`INSERT INTO widget_tokens(account_id,device_id,token_hash) VALUES($1,$2,$3)
            ON CONFLICT(account_id,device_id) DO UPDATE SET token_hash=EXCLUDED.token_hash,expires_at=now()+interval '90 days'`, [c.get('accountId'), input.deviceId, hash(token)]);
        return c.json({ token });
    });
    app.delete('/v1/account', async c => { await deleteAccount(db, c.get('accountId'), deps.revokeApple); return c.body(null, 204); });
    app.get('/v1/connections', async c => c.json({ items: (await db.query<Connection>('SELECT * FROM connections WHERE account_id=$1 ORDER BY created_at', [c.get('accountId')])).rows.map(connectionJSON) }));
    app.post('/v1/connections', async c => {
        const input = await json(c, z.object({ provider: providerSchema, token: z.string().min(1).max(4096) }));
        return c.json(await addConnection(c.get('accountId'), input.provider, input.token.trim()), 201);
    });
    app.put('/v1/connections/:id', async c => {
        const connection = await ownedConnection(db, c.get('accountId'), c.req.param('id'));
        const input = await json(c, z.object({ token: z.string().trim().min(1).max(4096) }).strict());
        const label = await providers.validate(connection.provider, input.token, connection.scope_id);
        const updated = await db.transaction(async tx => {
            const replacement = await one<Connection>(tx, `UPDATE connections SET label=$3,credential=$4,needs_reconnect=false
                WHERE id=$1 AND account_id=$2 RETURNING *`,
                [connection.id, connection.account_id, label, encrypt(input.token, `provider:${connection.account_id}:${connection.id}`)]);
            if (!replacement) throw new ApiError(404, 'not_found', 'Connection not found.');
            // Keep watch selections, baselines and active polling leases when recovering a connection.
            await tx.query('UPDATE projects SET next_poll_at=now(),failure_count=0,last_error=NULL WHERE connection_id=$1 AND watched', [connection.id]);
            return replacement;
        });
        return c.json(connectionJSON(updated));
    });
    app.delete('/v1/connections/:id', async c => {
        const connection = await ownedConnection(db, c.get('accountId'), c.req.param('id'));
        await db.query('DELETE FROM connections WHERE id=$1 AND account_id=$2', [connection.id, c.get('accountId')]);
        return c.body(null, 204);
    });
    app.post('/v1/connections/vercel/oauth', async c => {
        const state = opaqueToken();
        await db.query('INSERT INTO oauth_states(hash,account_id,expires_at) VALUES($1,$2,$3)', [hash(state), c.get('accountId'), new Date(Date.now() + 600000)]);
        const url = new URL(`https://vercel.com/integrations/${encodeURIComponent(required('VERCEL_INTEGRATION_SLUG'))}/new`);
        url.searchParams.set('state', state);
        url.searchParams.set('redirect_uri', `${required('PUBLIC_BASE_URL')}/v1/connections/vercel/oauth/callback`);
        return c.json({ url: url.toString() });
    });
    app.get('/v1/projects', async c => {
        const connection = await ownedConnection(db, c.get('accountId'), c.req.query('connectionId') ?? '');
        const remote = await providers.projects(connection, credential(connection));
        for (const project of remote) await db.query(`INSERT INTO projects(id,connection_id,remote_id,name,repository,metadata) VALUES($1,$2,$3,$4,$5,$6)
            ON CONFLICT(connection_id,remote_id) DO UPDATE SET name=EXCLUDED.name,repository=EXCLUDED.repository,metadata=EXCLUDED.metadata`,
            [randomUUID(), connection.id, project.remoteId, project.name, project.repository ?? null, JSON.stringify(project.metadata)]);
        const projects = await db.query<Project>('SELECT * FROM projects WHERE connection_id=$1 ORDER BY name', [connection.id]);
        return c.json({ items: projects.rows.map(project => projectJSON(project, connection.provider)) });
    });
    app.put('/v1/projects/:id/watch', async c => {
        const input = await json(c, z.object({ isWatched: z.boolean() }));
        const { project, connection } = await ownedProject(db, c.get('accountId'), c.req.param('id'));
        await db.transaction(async tx => {
            await tx.query('SELECT id FROM accounts WHERE id=$1 FOR UPDATE', [c.get('accountId')]);
            const count = await one<{ count: string }>(tx, 'SELECT count(*)::text AS count FROM projects p JOIN connections c ON c.id=p.connection_id WHERE c.account_id=$1 AND p.watched AND p.id<>$2', [c.get('accountId'), project.id]);
            if (input.isWatched && Number(count?.count) >= Number(process.env.MAX_WATCHED_PROJECTS ?? 10)) throw new ApiError(422, 'watch_limit', 'The watched project limit has been reached.');
            await tx.query('UPDATE projects SET watched=$2,baseline_at=CASE WHEN watched=$2 THEN baseline_at ELSE NULL END,next_poll_at=now() WHERE id=$1', [project.id, input.isWatched]);
            if (!input.isWatched) {
                await tx.query('DELETE FROM live_activities WHERE build_id IN (SELECT id FROM builds WHERE project_id=$1)', [project.id]);
                await tx.query('DELETE FROM outbox WHERE event_id IN (SELECT e.id FROM events e JOIN builds b ON b.id=e.build_id WHERE b.project_id=$1)', [project.id]);
            }
        });
        return c.json(projectJSON({ ...project, watched: input.isWatched }, connection.provider));
    });
    async function repositories(accountId: string) {
        const projects = await db.query<Project & { provider: Provider }>('SELECT p.*,c.provider FROM projects p JOIN connections c ON c.id=p.connection_id WHERE c.account_id=$1 AND p.watched ORDER BY p.name', [accountId]);
        const groups = new Map<string, { id: string; name: string; repository: string | null; builds: Build[] }>();
        for (const project of projects.rows) {
            const key = project.repository?.replace(/\.git$/, '').replace(/\/$/, '').toLowerCase() ?? project.id;
            const group = groups.get(key) ?? { id: hash(key).slice(0, 32), name: project.name, repository: project.repository, builds: [] };
            const builds = await db.query<{ data: Build }>("SELECT data FROM builds WHERE project_id=$1 ORDER BY (status IN ('running','queued','approval')) DESC,(data->>'startedAt') DESC NULLS LAST,id DESC LIMIT 30", [project.id]);
            group.builds.push(...builds.rows.map(row => row.data));
            groups.set(key, group);
        }
        const lastPolled = projects.rows.filter(p => p.last_polled_at).map(p => new Date(p.last_polled_at!).getTime());
        return { items: [...groups.values()], updatedAt: lastPolled.length === projects.rows.length && lastPolled.length ? new Date(Math.min(...lastPolled)).toISOString() : new Date(0).toISOString() };
    }
    app.get('/v1/repositories', async c => c.json(await repositories(c.get('accountId'))));
    app.get('/v1/builds/:id', async c => {
        const { build, project, connection } = await ownedBuild(db, c.get('accountId'), c.req.param('id'));
        try {
            const remote = await providers.detail(build, project, connection, credential(connection));
            const { remoteId: _remoteId, metadata: _metadata, ...detail } = remote;
            return c.json({ ...detail, id: build.id, updatedAt: new Date().toISOString() });
        } catch (error) {
            if (error instanceof ProviderError && [401, 403].includes(error.status)) await db.query('UPDATE connections SET needs_reconnect=true WHERE id=$1', [connection.id]);
            throw error;
        }
    });
    async function perform(c: Context<Env>, kind: string, project: Project, connection: Connection, input: Record<string, string>, build?: StoredBuild) {
        const key = z.string().min(8).max(128).parse(c.req.header('Idempotency-Key'));
        const accountId = c.get('accountId');
        const requestHash = hash(JSON.stringify({ kind, projectId: project.id, buildId: build?.id, input }));
        const existing = await one<{ id: string; status: string; request_hash: string }>(db, 'SELECT id,status,request_hash FROM actions WHERE account_id=$1 AND idempotency_key=$2', [accountId, key]);
        if (existing) {
            if (existing.request_hash !== requestHash) throw new ApiError(409, 'idempotency_conflict', 'This request key was already used for another action.');
            return c.json({ id: existing.id, status: existing.status });
        }
        const token = credential(connection);
        if (build) {
            const fresh = await providers.detail(build, project, connection, token);
            if (!fresh.availableActions.includes(kind)) throw new ApiError(409, 'action_unavailable', 'This action is no longer available. Refresh the build.');
            if (kind === 'approve' && !fresh.jobs.some(job => job.status === 'approval' && job.approvalRequestId === input.approvalRequestId)) throw new ApiError(409, 'approval_unavailable', 'This approval is no longer pending.');
        } else {
            if (connection.provider !== 'circleci') throw new ApiError(422, 'unsupported_action', 'Branch deployment is available for CircleCI projects.');
            const accessible = await providers.projects(connection, token);
            if (!accessible.some(p => p.remoteId === project.remote_id)) throw new ApiError(403, 'provider_permission', 'This project is no longer available to your provider account.');
        }
        const actionId = randomUUID();
        const inserted = await db.query(`INSERT INTO actions(id,account_id,project_id,build_id,idempotency_key,request_hash,kind,request) VALUES($1,$2,$3,$4,$5,$6,$7,$8)
            ON CONFLICT(account_id,idempotency_key) DO NOTHING RETURNING id`, [actionId, accountId, project.id, build?.id ?? null, key, requestHash, kind, JSON.stringify(input)]);
        if (!inserted.rows.length) {
            const winner = await one<{ id: string; status: string; request_hash: string }>(db, 'SELECT id,status,request_hash FROM actions WHERE account_id=$1 AND idempotency_key=$2', [accountId, key]);
            if (winner?.request_hash !== requestHash) throw new ApiError(409, 'idempotency_conflict', 'This request key was already used for another action.');
            return c.json({ id: winner.id, status: winner.status });
        }
        try {
            const result = await providers.action(kind, project, connection, token, build?.remote_id, input);
            await db.query("UPDATE actions SET status='succeeded',provider_response=$2 WHERE id=$1", [actionId, JSON.stringify(result)]);
            await db.query('UPDATE projects SET next_poll_at=now() WHERE id=$1', [project.id]);
            return c.json({ id: actionId, status: 'succeeded' }, 202);
        } catch (error) {
            const certain = error instanceof ProviderError && error.status >= 400 && error.status < 500;
            await db.query('UPDATE actions SET status=$2,error=$3 WHERE id=$1', [actionId, certain ? 'failed' : 'uncertain', certain ? 'Provider rejected the action.' : 'Provider outcome is unknown; check the provider before trying again.']);
            return c.json({ id: actionId, status: certain ? 'failed' : 'uncertain' }, 202);
        }
    }
    app.post('/v1/builds/:id/actions', async c => {
        const input = await json(c, z.object({ action: z.enum(['approve', 'retry', 'cancel']), approvalRequestId: z.string().uuid().optional() }));
        const { build, project, connection } = await ownedBuild(db, c.get('accountId'), c.req.param('id'));
        return perform(c, input.action, project, connection, input.approvalRequestId ? { approvalRequestId: input.approvalRequestId } : {}, build);
    });
    app.post('/v1/projects/:id/deploy', async c => {
        const input = await json(c, z.object({ branch: z.string().trim().min(1).max(250), environment: z.string().trim().max(100).optional() }));
        const { project, connection } = await ownedProject(db, c.get('accountId'), c.req.param('id'));
        return perform(c, 'deploy', project, connection, { branch: input.branch, ...(input.environment ? { environment: input.environment } : {}) });
    });
    app.get('/v1/actions/:id', async c => {
        const action = await one<{ id: string; status: string }>(db, 'SELECT id,status FROM actions WHERE id=$1 AND account_id=$2', [id(c.req.param('id')), c.get('accountId')]);
        if (!action) throw new ApiError(404, 'not_found', 'Action not found.');
        return c.json(action);
    });
    app.get('/v1/activity', async c => {
        let before = new Date('9999-01-01'), beforeId = 'ffffffff-ffff-ffff-ffff-ffffffffffff';
        const cursor = c.req.query('cursor');
        if (cursor) {
            try {
                const parsed = z.object({ time: z.string().datetime(), id: UUID }).parse(JSON.parse(Buffer.from(cursor, 'base64url').toString()));
                before = new Date(parsed.time); beforeId = parsed.id;
            } catch { throw new ApiError(400, 'invalid_cursor', 'Invalid activity cursor.'); }
        }
        const rows = (await db.query<{ id: string; occurred_at: Date; data: unknown }>('SELECT id,occurred_at,data FROM events WHERE account_id=$1 AND (occurred_at,id)<($2,$3::uuid) ORDER BY occurred_at DESC,id DESC LIMIT 51', [c.get('accountId'), before, beforeId])).rows;
        const page = rows.slice(0, 50), last = page.at(-1);
        return c.json({ items: page.map(row => row.data), ...(rows.length > 50 && last ? { nextCursor: Buffer.from(JSON.stringify({ time: new Date(last.occurred_at).toISOString(), id: last.id })).toString('base64url') } : {}) });
    });
    app.get('/v1/preferences', async c => c.json((await one<{ preferences: Preferences }>(db, 'SELECT preferences FROM accounts WHERE id=$1', [c.get('accountId')]))!.preferences));
    app.put('/v1/preferences', async c => {
        const preferences = await json(c, preferencesSchema);
        await db.query('UPDATE accounts SET preferences=$2 WHERE id=$1', [c.get('accountId'), JSON.stringify(preferences)]);
        return c.json(preferences);
    });
    app.put('/v1/devices', async c => {
        const input = await json(c, registrationSchema.extend({ deviceId: z.string().min(1).max(128) }));
        await db.transaction(async tx => {
            await tx.query('DELETE FROM devices WHERE token=$1 AND environment=$2 AND account_id<>$3', [input.token, input.environment, c.get('accountId')]);
            await tx.query(`INSERT INTO devices(id,account_id,token,environment) VALUES($1,$2,$3,$4) ON CONFLICT(account_id,id) DO UPDATE SET token=EXCLUDED.token,environment=EXCLUDED.environment,updated_at=now()`,
                [input.deviceId, c.get('accountId'), input.token, input.environment]);
        });
        return c.body(null, 204);
    });
    app.delete('/v1/devices/:id', async c => { await db.query('DELETE FROM widget_tokens WHERE device_id=$1 AND account_id=$2', [c.req.param('id'), c.get('accountId')]); await db.query('DELETE FROM devices WHERE id=$1 AND account_id=$2', [c.req.param('id'), c.get('accountId')]); return c.body(null, 204); });
    app.put('/v1/live-activities/:id', async c => {
        const input = await json(c, registrationSchema.extend({ buildId: UUID }));
        const activityId = z.string().min(1).max(64).parse(c.req.param('id'));
        await ownedBuild(db, c.get('accountId'), input.buildId);
        await db.query(`INSERT INTO live_activities(id,account_id,build_id,token,environment) VALUES($1,$2,$3,$4,$5)
            ON CONFLICT(account_id,id) DO UPDATE SET token=EXCLUDED.token,environment=EXCLUDED.environment`, [activityId, c.get('accountId'), input.buildId, input.token, input.environment]);
        return c.body(null, 204);
    });
    app.delete('/v1/live-activities/:id', async c => { await db.query('DELETE FROM live_activities WHERE id=$1 AND account_id=$2', [c.req.param('id'), c.get('accountId')]); return c.body(null, 204); });
    return app;
}
