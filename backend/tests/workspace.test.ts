import { randomUUID } from 'node:crypto';
import { PGlite } from '@electric-sql/pglite';
import { afterAll, beforeAll, describe, expect, it, vi } from 'vitest';
import { login, authenticate } from '../src/auth.js';
import { Connections, sealProviderCredential } from '../src/connections.js';
import { migrations } from '../src/migrations.js';
import type { ProviderClient, RemoteProject } from '../src/providers/contracts.js';
import { repositories } from '../src/repositories.js';
import { one, type Database } from '../src/storage.js';
import type { Build } from '../src/types.js';
import { workspace } from '../src/workspace.js';

let pg: PGlite;
let db: Database;
const existingId = randomUUID();
const providers: ProviderClient = {
    validate: async () => 'Workspace test', projects: vi.fn(async (): Promise<RemoteProject[]> => []),
    builds: async () => [], detail: vi.fn(), action: vi.fn(),
};

beforeAll(async () => {
    process.env.CREDENTIAL_ENCRYPTION_KEY = Buffer.alloc(32, 7).toString('base64');
    process.env.SESSION_SIGNING_KEY = Buffer.alloc(32, 9).toString('base64');
    pg = new PGlite();
    for (const migration of await migrations()) {
        await pg.exec(migration.sql);
        if (migration.name === '001_initial.sql') await pg.query('INSERT INTO accounts(id,apple_subject) VALUES($1,$2)', [existingId, randomUUID()]);
    }
    db = {
        query: (sql, values) => pg.query(sql, values),
        transaction: body => pg.transaction(tx => body({ query: (sql, values) => tx.query(sql, values) })),
    };
});
afterAll(async () => pg.close());

async function account() {
    const token = (await login(db, randomUUID(), { subject: randomUUID(), expiresAt: new Date(Date.now() + 600000) }, 'apple-refresh')).accessToken;
    return { id: await authenticate(db, token), token };
}

async function connection(accountId: string) {
    const id = randomUUID();
    await db.query("INSERT INTO connections(id,account_id,provider,label,credential) VALUES($1,$2,'circleci','CircleCI',$3)",
        [id, accountId, sealProviderCredential('test-secret', accountId, id)]);
    return id;
}

async function project(connectionId: string, name: string, watched = true, repository: string | null = null) {
    const id = randomUUID();
    await db.query('INSERT INTO projects(id,connection_id,remote_id,name,watched,repository) VALUES($1,$2,$3,$4,$5,$6)',
        [id, connectionId, randomUUID(), name, watched, repository]);
    return id;
}

function build(projectId: string, status: Build['status'], ordinal: number, startedAt?: string): Build {
    return {
        id: randomUUID(), projectId, provider: 'circleci', projectName: 'Example', branch: `branch-${ordinal}`,
        status, startedAt, updatedAt: '2026-01-01T00:00:00.000Z', jobs: [], availableActions: [],
    };
}

async function insertBuilds(builds: Build[]) {
    await db.query(`INSERT INTO builds(id,project_id,remote_id,status,data)
        SELECT (value->>'id')::uuid,(value->>'projectId')::uuid,value->>'id',value->>'status',value
        FROM jsonb_array_elements($1::jsonb)`, [JSON.stringify(builds)]);
}

describe('workspace projection', () => {
    it('carries each run\'s jobs so the apps can name the approval gate and offer auto-approve', async () => {
        const owner = await account();
        const projectId = await project(await connection(owner.id), 'Gated');
        const gated: Build = {
            ...build(projectId, 'approval', 1, '2026-01-01T00:00:00.000Z'),
            jobs: [
                { id: 'job-build', name: 'build', status: 'success' },
                { id: 'job-gate', name: 'hold-for-deploy', status: 'approval', approvalRequestId: 'approval-7' },
            ],
            availableActions: ['approve', 'cancel'],
        };
        await insertBuilds([gated]);
        const builds = (await workspace(db, owner.id)).data?.repositories.items.flatMap(item => item.builds) ?? [];
        expect(builds).toHaveLength(1);
        expect(builds[0]?.jobs).toEqual(gated.jobs);
        expect(builds[0]?.availableActions).toEqual(['approve', 'cancel']);
    });

    it('backfills existing accounts and returns the cached account catalog without discovering anything', async () => {
        const owner = await account(), other = await account();
        const saved = await connection(owner.id), hidden = await connection(other.id);
        const published = await project(saved, 'Example'), catalogOnly = await project(saved, 'Unwatched', false);
        await project(hidden, 'Separate account');
        expect((await workspace(db, existingId)).data?.projects).toEqual([]);

        const { createApp } = await import('../src/app.js');
        const app = createApp({ db, providers });
        const response = await app.request('/v1/workspace', { headers: { Authorization: `Bearer ${owner.token}` } });
        expect(response.status).toBe(200);
        expect(response.headers.get('Cache-Control')).toMatch(/private|no-store/);
        const tag = response.headers.get('ETag')!;
        const body = await response.json();
        expect(body.connections).toEqual([{ id: saved, provider: 'circleci', label: 'CircleCI', needsReconnect: false }]);
        expect(body.projects.map((p: { id: string }) => p.id)).toEqual([published, catalogOnly]);
        expect(body.repositories.items).toHaveLength(1);
        expect(body.repositories.items[0].builds).toEqual([]);
        expect(providers.projects).not.toHaveBeenCalled();
        expect(JSON.stringify(body)).not.toContain('test-secret');

        const unchanged = await app.request('/v1/workspace', { headers: { Authorization: `Bearer ${owner.token}`, 'If-None-Match': `"other", W/${tag}` } });
        expect(unchanged.status).toBe(304);
        expect(await unchanged.text()).toBe('');
        expect(unchanged.headers.get('ETag')).toBe(tag);
        expect((await app.request('/v1/workspace', { headers: { 'If-None-Match': tag } })).status).toBe(401);
        expect((await app.request('/v1/workspace', { headers: { Authorization: `Bearer ${other.token}`, 'If-None-Match': tag } })).status).toBe(200);
    });

    it('skips project and build reads when the validator matches, and ignores scheduling writes', async () => {
        const owner = await account(), saved = await connection(owner.id), watched = await project(saved, 'Example');
        const item = build(watched, 'running', 1);
        await insertBuilds([item]);
        const before = await workspace(db, owner.id);
        await db.query("UPDATE projects SET last_polled_at=now(),next_poll_at=now()+interval '1 hour' WHERE id=$1", [watched]);
        await db.query('UPDATE builds SET observed_at=now(),data=data WHERE id=$1', [item.id]);

        const queries: { sql: string; values?: unknown[] }[] = [];
        const measured = { query: async <T>(sql: string, values?: unknown[]) => {
            queries.push({ sql, values });
            return db.query<T>(sql, values);
        } };
        expect(await workspace(measured, owner.id, before.etag)).toEqual({ etag: before.etag, data: null });
        expect(queries).toHaveLength(1);
        const { sql, values } = queries[0]!;
        const plan = await one<{ 'QUERY PLAN': { Plan: Record<string, unknown> }[] }>(db, `EXPLAIN (ANALYZE, FORMAT JSON) ${sql}`, values);
        function executedRelations(node: Record<string, unknown>): string[] {
            const own = node['Relation Name'] && Number(node['Actual Loops']) > 0 ? [String(node['Relation Name'])] : [];
            return [...own, ...((node.Plans as Record<string, unknown>[] | undefined) ?? []).flatMap(executedRelations)];
        }
        const relations = executedRelations(plan!['QUERY PLAN'][0]!.Plan);
        expect(relations).not.toContain('projects');
        expect(relations).not.toContain('builds');

        await db.transaction(async tx => {
            await tx.query("UPDATE builds SET status='success',data=jsonb_set(data,'{status}','\"success\"') WHERE id=$1", [item.id]);
            await tx.query("UPDATE projects SET monitoring_mode='manual' WHERE id=$1", [watched]);
        });
        const after = await workspace(db, owner.id, before.etag);
        expect(after.etag).not.toBe(before.etag);
        expect(after.data?.projects[0]?.monitoringMode).toBe('manual');
        expect(after.data?.repositories.items[0]?.builds).toMatchObject([{ id: item.id, status: 'success' }]);
        await db.query("UPDATE accounts SET preferences=jsonb_set(preferences,'{started}','true') WHERE id=$1", [owner.id]);
        const savedPreferences = await workspace(db, owner.id, after.etag);
        expect(savedPreferences.data?.preferences.started).toBe(true);
        await db.query('DELETE FROM connections WHERE id=$1', [saved]);
        expect((await workspace(db, owner.id, savedPreferences.etag)).data?.repositories.items).toEqual([]);
    });

    it('limits and orders builds for each watched project in one repository read', async () => {
        const owner = await account(), saved = await connection(owner.id);
        const oneId = await project(saved, 'First', true, 'https://github.com/fntune/example.git');
        const twoId = await project(saved, 'Second', true, 'https://github.com/fntune/example');
        await project(saved, 'Watched with no builds');
        const hidden = await project(saved, 'Hidden', false);
        const done = Array.from({ length: 40 }, (_, index) => build(oneId, 'success', index, new Date(Date.UTC(2026, 0, index + 1)).toISOString()));
        const active = build(oneId, 'approval', 41);
        const second = build(twoId, 'failed', 42);
        await insertBuilds([...done, active, second, build(hidden, 'running', 43)]);
        const actual = vi.fn(db.query.bind(db));
        const result = await repositories({ query: actual as typeof db.query }, owner.id);
        expect(actual).toHaveBeenCalledTimes(1);
        expect(result.items.map(row => row.name)).toEqual(['First', 'Watched with no builds']);
        expect(result.items[0]?.builds.map(row => row.id)).toEqual([active.id, ...done.slice(-29).reverse().map(row => row.id), second.id]);
        expect(result.updatedAt).toBe('1970-01-01T00:00:00.000Z');
    });

    it('invalidates only when the ordered visible build data changes', async () => {
        const owner = await account(), saved = await connection(owner.id);
        const visible = await project(saved, 'Watched'), hidden = await project(saved, 'Unwatched', false);
        const at = '2026-01-15T00:00:00.000Z';
        const tied = Array.from({ length: 31 }, (_, index) => ({
            ...build(visible, 'success', index, at), id: `00000000-0000-4000-8000-${String(index + 1).padStart(12, '0')}`,
        }));
        await insertBuilds(tied);
        const original = await workspace(db, owner.id);
        const state = () => one(db, 'SELECT xmin::text AS version FROM workspace_project_builds WHERE project_id=$1', [visible]);
        const originalState = await state();
        expect(original.data?.repositories.items[0]?.builds.map(item => item.id)).toEqual(tied.slice(1).reverse().map(item => item.id));

        const older = build(visible, 'failed', 32, '2026-01-14T00:00:00.000Z');
        const unwatched = build(hidden, 'running', 33, at);
        await insertBuilds([older, unwatched]);
        await db.query("UPDATE builds SET data=jsonb_set(data,'{branch}','\"revised\"') WHERE id=ANY($1::uuid[])", [[tied[0]!.id, unwatched.id]]);
        await db.query('DELETE FROM builds WHERE id=ANY($1::uuid[])', [[older.id, unwatched.id]]);
        expect(await workspace(db, owner.id, original.etag)).toEqual({ data: null, etag: original.etag });
        expect(await state()).toEqual(originalState);

        await db.query('DELETE FROM builds WHERE id=$1', [tied[1]!.id]);
        const exposed = await workspace(db, owner.id, original.etag);
        expect(exposed.etag).not.toBe(original.etag);
        expect(exposed.data?.repositories.items[0]?.builds.at(-1)).toMatchObject({ id: tied[0]!.id, branch: 'revised' });

        await db.query("UPDATE builds SET data=jsonb_set(data,'{branch}','\"visible edit\"') WHERE id=$1", [tied[0]!.id]);
        const edited = await workspace(db, owner.id, exposed.etag);
        expect(edited.etag).not.toBe(exposed.etag);
        expect(edited.data?.repositories.items[0]?.builds.at(-1)?.branch).toBe('visible edit');
    });
});

it('preserves the first live event when rewatching a webhook-monitored project', async () => {
    const owner = await account(), saved = await connection(owner.id), watched = await project(saved, 'Example');
    await db.query("UPDATE projects SET monitoring_mode='webhook',baseline_at='2026-01-01' WHERE id=$1", [watched]);
    const service = new Connections(db, providers);
    await service.setWatched(owner.id, watched, false);
    expect((await one(db, 'SELECT baseline_at FROM projects WHERE id=$1', [watched]))).toEqual({ baseline_at: null });
    await service.setWatched(owner.id, watched, true);
    const state = await one<{ baseline_at: Date; monitoring_since: Date; monitoring_mode: string }>(db,
        'SELECT baseline_at,monitoring_since,monitoring_mode FROM projects WHERE id=$1', [watched]);
    expect(state?.monitoring_mode).toBe('webhook');
    expect(state?.baseline_at).toEqual(state?.monitoring_since);
    expect(state?.baseline_at.getTime()).toBeGreaterThan(new Date('2026-01-01').getTime());
});

it('preserves a new watch without starting legacy monitoring after cutover', async () => {
    const owner = await account(), saved = await connection(owner.id), watched = await project(saved, 'Example', false);
    vi.stubEnv('RUNSNEXT_LEGACY_POLLING', '0');
    try {
        const service = new Connections(db, providers);
        await service.setWatched(owner.id, watched, true);
        const snapshot = await workspace(db, owner.id);
        expect(snapshot.data?.projects[0]).toMatchObject({ id: watched, isWatched: true, monitoringMode: 'manual' });
        await service.setWatched(owner.id, watched, true);
        expect((await workspace(db, owner.id, snapshot.etag)).data).toBeNull();
    } finally { vi.unstubAllEnvs(); }
});

describe('explicit project discovery', () => {
    it('refreshes the catalog only for the connection owner', async () => {
        const owner = await account(), other = await account(), saved = await connection(owner.id);
        const list = vi.fn(async () => [{ remoteId: 'example/project', name: 'Example', metadata: {} }]);
        const { createApp } = await import('../src/app.js');
        const app = createApp({ db, providers: { ...providers, projects: list } });
        const endpoint = `/v1/connections/${saved}/projects/refresh`;
        const refresh = (token?: string) => app.request(endpoint, {
            method: 'POST', headers: token ? { Authorization: `Bearer ${token}` } : undefined,
        });
        expect((await refresh()).status).toBe(401);
        expect((await refresh(other.token)).status).toBe(404);
        expect(list).not.toHaveBeenCalled();
        const cached = await workspace(db, owner.id);
        const success = await refresh(owner.token);
        expect(success.status).toBe(200);
        expect(await success.json()).toMatchObject({ items: [{ connectionId: saved, name: 'Example', isWatched: false }] });
        expect(list).toHaveBeenCalledTimes(1);
        expect((await workspace(db, owner.id, cached.etag)).data?.projects).toMatchObject([{ connectionId: saved, name: 'Example' }]);
    });

    it('batches and deduplicates results and leaves unchanged rows intact', async () => {
        const owner = await account(), saved = await connection(owner.id);
        const catalog = Array.from({ length: 252 }, (_, index) => ({ remoteId: `example/${index}`, name: `Project ${index}`, metadata: {} }));
        const list = vi.fn(async () => [...catalog, { ...catalog[0]!, name: 'Last occurrence' }]);
        const service = new Connections(db, { ...providers, projects: list });
        const first = await service.discoverProjects(owner.id, saved);
        expect(first.items).toHaveLength(252);
        expect(first.items.find(p => p.name === 'Last occurrence')).toBeDefined();
        const before = await db.query('SELECT id,xmin::text AS version FROM projects WHERE connection_id=$1 ORDER BY id', [saved]);
        const cached = await workspace(db, owner.id);
        expect(await service.discoverProjects(owner.id, saved)).toEqual(first);
        expect(await db.query('SELECT id,xmin::text AS version FROM projects WHERE connection_id=$1 ORDER BY id', [saved])).toEqual(before);
        expect((await workspace(db, owner.id, cached.etag)).data).toBeNull();
        expect(list).toHaveBeenCalledTimes(2);
    });

    it('does not publish a discovery response obtained with replaced credentials', async () => {
        const owner = await account(), saved = await connection(owner.id);
        let began!: () => void, finish!: (projects: RemoteProject[]) => void;
        const started = new Promise<void>(resolve => { began = resolve; });
        const remote = new Promise<RemoteProject[]>(resolve => { finish = resolve; });
        const service = new Connections(db, { ...providers, projects: async () => { began(); return remote; } });
        const pending = service.discoverProjects(owner.id, saved);
        const rejected = expect(pending).rejects.toMatchObject({ code: 'connection_changed' });
        await started;
        await service.replace(owner.id, saved, 'replacement');
        finish([{ remoteId: 'old', name: 'Obsolete', metadata: {} }]);
        await rejected;
        expect((await workspace(db, owner.id)).data?.projects).toEqual([]);
    });
});

describe('production branch storage', () => {
    it('gives accounts that predate the setting the default patterns and survives a second migration run', async () => {
        expect((await one<{ production_branches: string[] }>(db, 'SELECT production_branches FROM accounts WHERE id=$1', [existingId]))!.production_branches)
            .toEqual(['main', 'master']);
        await db.query("UPDATE accounts SET production_branches=ARRAY['trunk'] WHERE id=$1", [existingId]);
        const migration = (await migrations()).find(item => item.name === '006_production_branches.sql')!;
        await pg.exec(migration.sql);
        expect((await one<{ production_branches: string[] }>(db, 'SELECT production_branches FROM accounts WHERE id=$1', [existingId]))!.production_branches)
            .toEqual(['trunk']);
        await expect(db.query("UPDATE accounts SET production_branches='{}' WHERE id=$1", [existingId])).rejects.toThrow();
    });

    it('moves the workspace revision when the patterns change and not when they are saved unchanged', async () => {
        const owner = await account();
        const before = await workspace(db, owner.id);
        expect(before.data?.preferences.productionBranches).toEqual(['main', 'master']);
        await db.query("UPDATE accounts SET production_branches=ARRAY['main','release/*'] WHERE id=$1", [owner.id]);
        const after = await workspace(db, owner.id, before.etag);
        expect(after.etag).not.toBe(before.etag);
        expect(after.data?.preferences).toEqual({ success: true, failure: true, approval: true, started: false,
            productionBranches: ['main', 'release/*'] });
        await db.query("UPDATE accounts SET production_branches=ARRAY['main','release/*'] WHERE id=$1", [owner.id]);
        const unchanged = await workspace(db, owner.id, after.etag);
        expect(unchanged.etag).toBe(after.etag);
        expect(unchanged.data).toBeNull();
    });
});

describe('project ordering', () => {
    it('persists custom order across workspace and repositories, bumps ETag, enforces ownership, and clears on unwatch', async () => {
        const owner = await account(), other = await account();
        const ownerConn = await connection(owner.id), otherConn = await connection(other.id);
        const alpha = await project(ownerConn, 'alpha');
        const beta = await project(ownerConn, 'beta');
        const gamma = await project(ownerConn, 'gamma');
        const foreign = await project(otherConn, 'foreign');
        const { createApp } = await import('../src/app.js');
        const app = createApp({ db, providers });

        const initial = await workspace(db, owner.id);
        expect(initial.data?.projects.map(item => item.name)).toEqual(['alpha', 'beta', 'gamma']);
        expect(initial.data?.repositories.items.map(item => item.name)).toEqual(['alpha', 'beta', 'gamma']);

        const putOrder = (token: string, projectIds: string[]) => app.request('/v1/projects/order', {
            method: 'PUT',
            headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
            body: JSON.stringify({ projectIds }),
        });

        expect((await putOrder(owner.token, [alpha, alpha])).status).toBe(400);
        expect((await putOrder(owner.token, [gamma, foreign])).status).toBe(404);
        expect((await putOrder(other.token, [gamma, alpha])).status).toBe(404);

        const saved = await putOrder(owner.token, [gamma, alpha]);
        expect(saved.status).toBe(200);
        expect(await saved.json()).toEqual({ projectIds: [gamma, alpha] });

        const reordered = await workspace(db, owner.id, initial.etag);
        expect(reordered.etag).not.toBe(initial.etag);
        expect(reordered.data?.projects.map(item => ({ name: item.name, sortOrder: item.sortOrder }))).toEqual([
            { name: 'gamma', sortOrder: 0 },
            { name: 'alpha', sortOrder: 1 },
            { name: 'beta', sortOrder: 2 },
        ]);
        expect(reordered.data?.repositories.items.map(item => item.name)).toEqual(['gamma', 'alpha', 'beta']);

        // Saving the same order again leaves the workspace revision unchanged.
        expect((await putOrder(owner.token, [gamma, alpha, beta])).status).toBe(200);
        const unchanged = await workspace(db, owner.id, reordered.etag);
        expect(unchanged.etag).toBe(reordered.etag);
        expect(unchanged.data).toBeNull();

        // Unwatching clears sort_order so re-watching falls back after explicitly ordered projects.
        const service = new Connections(db, providers);
        await service.setWatched(owner.id, gamma, false);
        expect((await one<{ sort_order: number | null }>(db, 'SELECT sort_order FROM projects WHERE id=$1', [gamma]))?.sort_order).toBeNull();
    });
});
