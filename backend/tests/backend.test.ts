import { readFile } from 'node:fs/promises';
import { randomUUID } from 'node:crypto';
import { PGlite } from '@electric-sql/pglite';
import { afterAll, beforeAll, beforeEach, describe, expect, it, vi } from 'vitest';
import { createApp } from '../src/app.js';
import type { Database } from '../src/db.js';
import { one } from '../src/db.js';
import { authenticate, login, refresh } from '../src/auth.js';
import { decrypt, encrypt, hash } from '../src/crypto.js';
import { HTTPProviders, circleJobs, normalizeStatus, type ProviderClient } from '../src/providers.js';
import { acceptsObservation, dispatchPushes, livePayload, pollProject, saveObservations } from '../src/monitor.js';
import { deliverPush } from '../src/apns.js';
import { ProviderError, type Connection, type Project, type ProviderBuild } from '../src/types.js';

let pg: PGlite, db: Database;
const providers: ProviderClient = {
    validate: vi.fn(async () => 'Example Account'),
    projects: vi.fn(async () => [{ remoteId: 'github/fntune/demo', name: 'demo', metadata: { slug: 'gh/fntune/demo' } }]),
    builds: vi.fn(async () => []),
    detail: vi.fn(),
    action: vi.fn(async () => ({ id: 'provider-action' })),
};
beforeAll(async () => {
    process.env.CREDENTIAL_ENCRYPTION_KEY = Buffer.alloc(32, 7).toString('base64');
    process.env.SESSION_SIGNING_KEY = Buffer.alloc(32, 9).toString('base64');
    process.env.VERCEL_INTEGRATION_SLUG = 'build-notifier';
    process.env.PUBLIC_BASE_URL = 'https://build.example.com';
    pg = new PGlite();
    await pg.exec(await readFile(new URL('../migrations/001_initial.sql', import.meta.url), 'utf8'));
    db = { query: (sql, values) => pg.query(sql, values), transaction: body => pg.transaction(tx => body({ query: (sql, values) => tx.query(sql, values) })) };
});
beforeEach(async () => {
    await pg.exec('TRUNCATE accounts,consumed_apple_tokens CASCADE');
    vi.clearAllMocks();
});
afterAll(async () => pg.close());
async function account(subject = randomUUID()) {
    const tokens = await login(db, randomUUID(), { subject, expiresAt: new Date(Date.now() + 600000) }, 'apple-refresh');
    const id = await authenticate(db, tokens.accessToken);
    return { id, ...tokens };
}
async function seed(owner: string) {
    const connectionId = randomUUID(), projectId = randomUUID();
    const connection = (await db.query<Connection>('INSERT INTO connections(id,account_id,provider,label,credential) VALUES($1,$2,$3,$4,$5) RETURNING *',
        [connectionId, owner, 'circleci', 'demo', encrypt('provider-secret', `provider:${owner}:${connectionId}`)])).rows[0]!;
    const project = (await db.query<Project>('INSERT INTO projects(id,connection_id,remote_id,name,watched) VALUES($1,$2,$3,$4,true) RETURNING *', [projectId, connectionId, 'github/fntune/demo', 'demo'])).rows[0]!;
    return { connection, project };
}
function build(projectId: string, status: ProviderBuild['status'] = 'running', remoteId = 'workflow-1'): ProviderBuild {
    return { remoteId, projectId, provider: 'circleci', projectName: 'demo', branch: 'main', status,
        startedAt: new Date().toISOString(), updatedAt: new Date().toISOString(), jobs: [], availableActions: ['cancel'] };
}
function request(app: ReturnType<typeof createApp>, token: string, path: string, method = 'GET', body?: unknown, headers: Record<string, string> = {}) {
    return app.request(path, { method, headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json', ...headers }, ...(body === undefined ? {} : { body: JSON.stringify(body) }) });
}
describe('credentials and sessions', () => {
    it('encrypts credentials with identity-bound authenticated encryption', () => {
        const value = encrypt('secret', 'owner-1');
        expect(value).not.toContain('secret');
        expect(decrypt(value, 'owner-1')).toBe('secret');
        expect(() => decrypt(value, 'owner-2')).toThrow();
        expect(() => decrypt(value.slice(0, -3), 'owner-1')).toThrow();
    });
    it('rejects Apple token replay and rotates revocable refresh tokens', async () => {
        const identity = { subject: 'apple-1', expiresAt: new Date(Date.now() + 600000) };
        const first = await login(db, 'signed-token', identity, 'apple-refresh');
        await expect(login(db, 'signed-token', identity, 'apple-refresh')).rejects.toMatchObject({ code: 'replayed_identity' });
        const second = await refresh(db, first.refreshToken);
        await expect(authenticate(db, first.accessToken)).rejects.toMatchObject({ code: 'session_expired' });
        await expect(refresh(db, first.refreshToken)).rejects.toMatchObject({ code: 'session_expired' });
        expect(await authenticate(db, second.accessToken)).toBeTruthy();
        expect((await one<{ refresh_hash: string }>(db, 'SELECT refresh_hash FROM sessions WHERE revoked_at IS NULL'))?.refresh_hash).toBe(hash(second.refreshToken));
    });
    it('account deletion revokes Apple before cascading credentials and sessions', async () => {
        const owner = await account(); await seed(owner.id);
        const revoke = vi.fn(async () => {});
        const app = createApp({ db, providers, revokeApple: revoke });
        expect((await request(app, owner.accessToken, '/v1/account', 'DELETE')).status).toBe(204);
        expect(revoke).toHaveBeenCalledWith('apple-refresh');
        expect((await db.query('SELECT id FROM connections')).rows).toHaveLength(0);
        await expect(authenticate(db, owner.accessToken)).rejects.toThrow();
    });
    it('retains account if Apple revocation is unavailable', async () => {
        const owner = await account();
        const app = createApp({ db, providers, revokeApple: async () => { throw new Error('Unavailable'); } });
        expect((await request(app, owner.accessToken, '/v1/account', 'DELETE')).status).toBe(500);
        expect(await authenticate(db, owner.accessToken)).toBe(owner.id);
    });
});
describe('account isolation and connection lifecycle', () => {
    it('hides another account projects, builds and credentials', async () => {
        const owner = await account(), other = await account();
        const { project, connection } = await seed(owner.id);
        await saveObservations(db, project, connection, [build(project.id)]);
        const stored = (await db.query<{ id: string }>('SELECT id FROM builds')).rows[0]!;
        const app = createApp({ db, providers });
        expect((await request(app, other.accessToken, `/v1/projects?connectionId=${connection.id}`)).status).toBe(404);
        expect((await request(app, other.accessToken, `/v1/builds/${stored.id}`)).status).toBe(404);
        expect((await request(app, other.accessToken, `/v1/projects/${project.id}/watch`, 'PUT', { isWatched: false })).status).toBe(404);
        const visible = await (await request(app, owner.accessToken, '/v1/connections')).json();
        expect(JSON.stringify(visible)).not.toContain('credential');
        expect(JSON.stringify(visible)).not.toContain('provider-secret');
    });
    it('disconnect removes monitoring data and stops queued updates', async () => {
        const owner = await account(), { project, connection } = await seed(owner.id);
        await saveObservations(db, project, connection, [build(project.id)]);
        const app = createApp({ db, providers });
        expect((await request(app, owner.accessToken, `/v1/connections/${connection.id}`, 'DELETE')).status).toBe(204);
        expect((await db.query('SELECT id FROM builds')).rows).toHaveLength(0);
    });
    it('replaces an owned token without removing watched projects or build history', async () => {
        const owner = await account(), { project, connection } = await seed(owner.id);
        await saveObservations(db, project, connection, [build(project.id)]);
        const before = await one<Project>(db, 'SELECT * FROM projects WHERE id=$1', [project.id]);
        const lease = randomUUID();
        await db.query('UPDATE connections SET needs_reconnect=true WHERE id=$1', [connection.id]);
        await db.query("UPDATE projects SET next_poll_at=now()+interval '1 hour',failure_count=5,last_error='Reconnect',lease_id=$2,lease_until=now()+interval '5 minutes' WHERE id=$1", [project.id, lease]);
        const response = await request(createApp({ db, providers }), owner.accessToken, `/v1/connections/${connection.id}`, 'PUT', { token: '  replacement-secret  ' });
        expect(response.status).toBe(200);
        expect(await response.json()).toEqual({ id: connection.id, provider: 'circleci', label: 'Example Account', needsReconnect: false });
        expect(providers.validate).toHaveBeenCalledWith('circleci', 'replacement-secret', null);
        const updated = await one<Connection>(db, 'SELECT * FROM connections WHERE id=$1', [connection.id]);
        expect(decrypt(updated!.credential, `provider:${owner.id}:${connection.id}`)).toBe('replacement-secret');
        expect(updated!.credential).not.toContain('replacement-secret');
        expect((await db.query('SELECT id FROM connections')).rows).toHaveLength(1);
        const watched = await one<Project & { next_poll_at: Date; lease_id: string; last_error: string | null }>(db, 'SELECT * FROM projects WHERE id=$1', [project.id]);
        expect(watched).toMatchObject({ connection_id: connection.id, watched: true, baseline_at: before!.baseline_at, lease_id: lease, failure_count: 0, last_error: null });
        expect(watched!.next_poll_at.getTime()).toBeLessThanOrEqual(Date.now());
        expect((await db.query('SELECT id FROM builds WHERE project_id=$1', [project.id])).rows).toHaveLength(1);
    });
    it('keeps the existing Vercel team scope when replacing its token', async () => {
        const owner = await account(), { connection } = await seed(owner.id);
        await db.query("UPDATE connections SET provider='vercel',scope_id='team_existing' WHERE id=$1", [connection.id]);
        const response = await request(createApp({ db, providers }), owner.accessToken, `/v1/connections/${connection.id}`, 'PUT', { token: 'new-vercel-token' });
        expect(response.status).toBe(200);
        expect(providers.validate).toHaveBeenCalledWith('vercel', 'new-vercel-token', 'team_existing');
        expect((await one<Connection>(db, 'SELECT * FROM connections WHERE id=$1', [connection.id]))!.scope_id).toBe('team_existing');
    });
    it('preserves existing credentials and reconnect state when the replacement token is invalid', async () => {
        const owner = await account(), { connection, project } = await seed(owner.id);
        await db.query('UPDATE connections SET needs_reconnect=true WHERE id=$1', [connection.id]);
        const validate = vi.fn(async () => { throw new ProviderError(401); });
        const response = await request(createApp({ db, providers: { ...providers, validate } }), owner.accessToken, `/v1/connections/${connection.id}`, 'PUT', { token: 'bad-token' });
        expect(response.status).toBe(502);
        expect((await response.json()).error.code).toBe('provider_reconnect');
        expect(await one<Connection>(db, 'SELECT * FROM connections WHERE id=$1', [connection.id])).toMatchObject({ credential: connection.credential, label: connection.label, needs_reconnect: true });
        expect(await one<Project>(db, 'SELECT * FROM projects WHERE id=$1', [project.id])).toMatchObject({ watched: true, failure_count: project.failure_count });
    });
    it('denies cross-account token replacement before contacting the provider', async () => {
        const owner = await account(), other = await account(), { connection } = await seed(owner.id);
        const response = await request(createApp({ db, providers }), other.accessToken, `/v1/connections/${connection.id}`, 'PUT', { token: 'other-account-token' });
        expect(response.status).toBe(404);
        expect(providers.validate).not.toHaveBeenCalled();
        expect((await one<Connection>(db, 'SELECT * FROM connections WHERE id=$1', [connection.id]))!.credential).toBe(connection.credential);
    });
    it('rejects empty tokens and provider changes on replacement', async () => {
        const owner = await account(), { connection } = await seed(owner.id), app = createApp({ db, providers });
        for (const input of [{ token: '   ' }, { token: 'new-token', provider: 'vercel' }]) {
            expect((await request(app, owner.accessToken, `/v1/connections/${connection.id}`, 'PUT', input)).status).toBe(400);
        }
        expect(providers.validate).not.toHaveBeenCalled();
    });
    it('enforces the watched project limit transactionally', async () => {
        const owner = await account();
        for (let i = 0; i < 10; i++) await seed(owner.id);
        const { project } = await seed(owner.id);
        await db.query('UPDATE projects SET watched=false WHERE id=$1', [project.id]);
        const response = await request(createApp({ db, providers }), owner.accessToken, `/v1/projects/${project.id}/watch`, 'PUT', { isWatched: true });
        expect(response.status).toBe(422);
        expect((await response.json()).error.code).toBe('watch_limit');
    });
    it('uses one-time OAuth state and redirects without access tokens', async () => {
        const owner = await account(), exchange = vi.fn(async () => ({ access_token: 'oauth-token', team_id: 'team_1' }));
        const app = createApp({ db, providers, oauthExchange: exchange });
        const response = await request(app, owner.accessToken, '/v1/connections/vercel/oauth', 'POST');
        const url = new URL((await response.json()).url);
        const state = url.searchParams.get('state');
        const callback = `/v1/connections/vercel/oauth/callback?state=${state}&code=code-1`;
        const first = await app.request(callback);
        expect(first.status).toBe(302);
        expect(first.headers.get('location')).toBe('buildnotifier://oauth/complete');
        expect((await app.request(callback)).status).toBe(400);
        expect(exchange).toHaveBeenCalledTimes(1);
    });
});
describe('monitoring and push delivery', () => {
    it('seeds baseline silently, deduplicates transitions, and suppresses historical backfills', async () => {
        const owner = await account(), { project, connection } = await seed(owner.id);
        await db.query('INSERT INTO devices(id,account_id,token,environment) VALUES($1,$2,$3,$4)', ['phone', owner.id, 'a'.repeat(64), 'sandbox']);
        await saveObservations(db, project, connection, [build(project.id)]);
        expect((await db.query('SELECT id FROM events')).rows).toHaveLength(0);
        const finished = { ...build(project.id, 'failed'), finishedAt: new Date().toISOString() };
        await saveObservations(db, project, connection, [finished]);
        await saveObservations(db, project, connection, [finished]);
        await saveObservations(db, project, connection, [{ ...build(project.id, 'success', 'old'), startedAt: '2020-01-01T00:00:00Z', finishedAt: '2020-01-01T01:00:00Z' }]);
        expect((await db.query('SELECT id FROM events')).rows).toHaveLength(1);
        expect((await db.query('SELECT id FROM outbox')).rows).toHaveLength(1);
        const enqueue = vi.fn(async () => {});
        expect(await dispatchPushes(db, enqueue)).toBe(1);
        expect(enqueue.mock.calls).toHaveLength(1);
        const schedule = await db.query<{ aligned: boolean }>("SELECT next_poll_at=date_trunc('minute',last_polled_at)+interval '1 minute' AS aligned FROM projects WHERE id=$1", [project.id]);
        expect(schedule.rows[0]?.aligned).toBe(true);
    });
    it('rejects terminal state regression and respects preference filters', async () => {
        const incoming = build(randomUUID(), 'running');
        expect(acceptsObservation({ ...incoming, id: randomUUID(), status: 'success' }, incoming)).toBe(false);
        const owner = await account(), { project, connection } = await seed(owner.id);
        await db.query('UPDATE accounts SET preferences=$2 WHERE id=$1', [owner.id, JSON.stringify({ success: false, failure: false, approval: false, started: false })]);
        await saveObservations(db, project, connection, [build(project.id)]);
        await saveObservations(db, project, connection, [build(project.id, 'failed')]);
        expect((await db.query('SELECT id FROM events')).rows).toHaveLength(1);
        expect((await db.query('SELECT id FROM outbox')).rows).toHaveLength(0);
    });
    it('persists provider backoff and marks revoked connections', async () => {
        const owner = await account(), { project, connection } = await seed(owner.id);
        const limited = { ...providers, builds: vi.fn(async () => { throw new ProviderError(429, 600); }) };
        await pollProject(db, limited, project.id);
        const polled = await one<{ next_poll_at: Date; failure_count: number }>(db, 'SELECT next_poll_at,failure_count FROM projects WHERE id=$1', [project.id]);
        expect(polled!.next_poll_at.getTime() - Date.now()).toBeGreaterThan(590000);
        expect(polled!.failure_count).toBe(1);
        await pollProject(db, { ...providers, builds: async () => { throw new ProviderError(401); } }, project.id);
        expect((await one<Connection>(db, 'SELECT * FROM connections WHERE id=$1', [connection.id]))!.needs_reconnect).toBe(true);
    });
    it('build detail does not release a polling lease or advance project freshness', async () => {
        const owner = await account(), { project, connection } = await seed(owner.id);
        await saveObservations(db, project, connection, [build(project.id)]);
        const stored = (await db.query<{ id: string }>('SELECT id FROM builds')).rows[0]!;
        const lease = randomUUID();
        await db.query("UPDATE projects SET lease_id=$2,lease_until=now()+interval '5 minutes',last_polled_at='2020-01-01' WHERE id=$1", [project.id, lease]);
        const fresh = { ...providers, detail: vi.fn(async () => build(project.id, 'failed')) };
        expect((await request(createApp({ db, providers: fresh }), owner.accessToken, `/v1/builds/${stored.id}`)).status).toBe(200);
        const after = await one<{ lease_id: string; last_polled_at: Date }>(db, 'SELECT lease_id,last_polled_at FROM projects WHERE id=$1', [project.id]);
        expect(after!.lease_id).toBe(lease);
        expect(after!.last_polled_at.getUTCFullYear()).toBe(2020);
    });
    it('retries transient APNs failures only after backoff and deletes invalid tokens', async () => {
        const owner = await account(); const pushId = randomUUID();
        await db.query('INSERT INTO devices(id,account_id,token,environment) VALUES($1,$2,$3,$4)', ['phone', owner.id, 'abc', 'sandbox']);
        await db.query("INSERT INTO outbox(id,account_id,target_id,target_kind,token,environment,payload) VALUES($1,$2,'phone','device','abc','sandbox','{}')", [pushId, owner.id]);
        const send = vi.fn(async () => ({ status: 503 }));
        await deliverPush(db, pushId, send); await deliverPush(db, pushId, send);
        expect(send).toHaveBeenCalledTimes(1);
        await db.query('UPDATE outbox SET next_attempt_at=now() WHERE id=$1', [pushId]);
        await deliverPush(db, pushId, async () => ({ status: 410, reason: 'Unregistered' }));
        expect((await db.query('SELECT id FROM devices')).rows).toHaveLength(0);
        expect((await one<{ delivered_at: Date }>(db, 'SELECT delivered_at FROM outbox WHERE id=$1', [pushId]))?.delivered_at).toBeTruthy();
    });
    it('matches the ActivityKit contract with numeric Unix timestamps', async () => {
        const fixture = JSON.parse(await readFile(new URL('../../contracts/examples/live-activity.json', import.meta.url), 'utf8'));
        const payload = livePayload({ ...build(randomUUID()), id: randomUUID() }, 1720000000);
        expect(payload.aps['content-state']).toEqual({ status: 'running', branch: 'main', projectName: 'demo', updatedAt: 1720000000 });
        expect(Object.keys(payload.aps['content-state']).sort()).toEqual(Object.keys(fixture['content-state'] ?? fixture.aps?.['content-state'] ?? fixture).sort());
    });
});
describe('actions and widget scopes', () => {
    it('persists ambiguous actions and never repeats their provider side effect', async () => {
        const owner = await account(), { project } = await seed(owner.id);
        const action = vi.fn(async () => { throw new Error('Network disconnected after send'); });
        const app = createApp({ db, providers: { ...providers, action } });
        const send = () => request(app, owner.accessToken, `/v1/projects/${project.id}/deploy`, 'POST', { branch: 'main', environment: 'devnet' }, { 'Idempotency-Key': 'unique-key-1' });
        const first = await (await send()).json(), second = await (await send()).json();
        expect(first.status).toBe('uncertain'); expect(second.id).toBe(first.id); expect(action).toHaveBeenCalledTimes(1);
        const conflict = await request(app, owner.accessToken, `/v1/projects/${project.id}/deploy`, 'POST', { branch: 'other' }, { 'Idempotency-Key': 'unique-key-1' });
        expect(conflict.status).toBe(409);
    });
    it('only approves a currently pending authorized approval', async () => {
        const owner = await account(), { project, connection } = await seed(owner.id);
        await saveObservations(db, project, connection, [build(project.id, 'approval')]);
        const stored = (await db.query<{ id: string }>('SELECT id FROM builds')).rows[0]!;
        const app = createApp({ db, providers: { ...providers, detail: async () => ({ ...build(project.id, 'approval'), availableActions: ['approve'], jobs: [{ id: randomUUID(), name: 'deploy', status: 'queued', approvalRequestId: randomUUID() }] }) } });
        const response = await request(app, owner.accessToken, `/v1/builds/${stored.id}/actions`, 'POST', { action: 'approve', approvalRequestId: randomUUID() }, { 'Idempotency-Key': 'approval-key-1' });
        expect(response.status).toBe(409); expect(providers.action).not.toHaveBeenCalled();
    });
    it('widget credentials are read-only, rotate, and revoke on device deletion', async () => {
        const owner = await account(), app = createApp({ db, providers });
        const issue = async () => (await (await request(app, owner.accessToken, '/v1/widgets/token', 'POST', { deviceId: 'phone' })).json()).token;
        const first = await issue();
        expect((await request(app, first, '/v1/widgets/summary')).status).toBe(200);
        expect((await request(app, first, '/v1/account', 'DELETE')).status).toBe(401);
        const second = await issue();
        expect((await request(app, first, '/v1/widgets/summary')).status).toBe(401);
        await request(app, owner.accessToken, '/v1/devices/phone', 'DELETE');
        expect((await request(app, second, '/v1/widgets/summary')).status).toBe(401);
    });
});
describe('provider contracts', () => {
    it('maps blocked jobs to queued and only actionable approval holds to approval', () => {
        const jobs = circleJobs([{ id: 'a', type: 'approval', status: 'blocked', name: 'wait' }, { id: 'b', type: 'approval', status: 'on_hold', name: 'release' }]);
        expect(jobs[0]?.status).toBe('queued'); expect(jobs[1]?.status).toBe('approval'); expect(jobs[1]?.approvalRequestId).toBe('b');
        expect(normalizeStatus('READY')).toBe('success');
    });
    it('preserves optional env pipeline parameter and never leaks tokens in URLs', async () => {
        const fetcher = vi.fn(async (_url: any, _init: any) => new Response('{}', { status: 200 }));
        const http = new HTTPProviders(fetcher as typeof fetch);
        const project = { id: randomUUID(), remote_id: 'github/fntune/demo', metadata: { slug: 'gh/fntune/demo' } } as unknown as Project;
        const connection = { provider: 'circleci' } as Connection;
        await http.action('deploy', project, connection, 'super-secret', undefined, { branch: 'feature/test', environment: 'devnet' });
        const [url, init] = fetcher.mock.calls[0]!;
        expect(url).toBe('https://circleci.com/api/v2/project/gh/fntune/demo/pipeline');
        expect(JSON.parse(init.body)).toEqual({ branch: 'feature/test', parameters: { env: 'devnet' } });
        expect(init.headers['Circle-Token']).toBe('super-secret');
    });
});
