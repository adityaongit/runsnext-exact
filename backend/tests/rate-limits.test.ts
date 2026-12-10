import { randomUUID } from 'node:crypto';
import { readFile } from 'node:fs/promises';
import { PGlite } from '@electric-sql/pglite';
import { afterAll, afterEach, beforeAll, beforeEach, describe, expect, it, vi } from 'vitest';
import { createApp } from '../src/app.js';
import type { Database } from '../src/storage.js';
import { one } from '../src/storage.js';
import { authenticate, login } from '../src/auth.js';
import type { ProviderClient } from '../src/providers/contracts.js';
import { retainRecentHistory } from '../src/jobs.js';
import { migrations } from '../src/migrations.js';
import { rateLimit } from '../src/rate-limits.js';

let pg: PGlite, db: Database;
const providers: ProviderClient = {
    validate: vi.fn(async () => 'Example Account'),
    projects: vi.fn(async () => []),
    builds: vi.fn(async () => []),
    detail: vi.fn(),
    action: vi.fn(async () => ({ id: 'provider-action' })),
};
const start = Date.parse('2026-11-28T00:00:30Z');
let clock = start;
beforeAll(async () => {
    process.env.CREDENTIAL_ENCRYPTION_KEY = Buffer.alloc(32, 7).toString('base64');
    process.env.SESSION_SIGNING_KEY = Buffer.alloc(32, 9).toString('base64');
    pg = new PGlite();
    for (const migration of await migrations()) await pg.exec(migration.sql);
    db = { query: (sql, values) => pg.query(sql, values), transaction: body => pg.transaction(tx => body({ query: (sql, values) => tx.query(sql, values) })) };
});
beforeEach(async () => {
    await pg.exec('TRUNCATE accounts,consumed_apple_tokens,rate_limits CASCADE');
    clock = start;
    vi.clearAllMocks();
});
afterEach(() => { vi.unstubAllEnvs(); });
afterAll(async () => pg.close());

const app = (deps: Partial<Parameters<typeof createApp>[0]> = {}) => createApp({ db, providers, now: () => clock, ...deps });
async function account() {
    const tokens = await login(db, randomUUID(), { subject: randomUUID(), expiresAt: new Date(Date.now() + 600000) }, 'apple-refresh');
    return { id: await authenticate(db, tokens.accessToken), ...tokens };
}
function send(target: ReturnType<typeof createApp>, path: string, method: string, options: { token?: string; address?: string; body?: unknown } = {}) {
    return target.request(path, { method, headers: {
        'Content-Type': 'application/json',
        ...(options.token ? { Authorization: `Bearer ${options.token}` } : {}),
        ...(options.address ? { 'X-Forwarded-For': `${options.address}, 10.0.0.1` } : {}),
    }, ...(method === 'GET' ? {} : { body: JSON.stringify(options.body ?? {}) }) });
}
const preferences = { success: true, failure: true, approval: true, started: false };
const counters = async () => Number((await one<{ count: string }>(db, 'SELECT count(*)::text AS count FROM rate_limits'))!.count);

describe('rate limits', () => {
    it('limits sign-in by client address and answers 429 with Retry-After in the API error shape', async () => {
        vi.stubEnv('RATE_LIMIT_SIGN_IN_MAX', '2');
        const api = app();
        for (let attempt = 0; attempt < 2; attempt++) expect((await send(api, '/v1/auth/apple', 'POST', { address: '203.0.113.5' })).status).toBe(400);
        const limited = await send(api, '/v1/auth/apple', 'POST', { address: '203.0.113.5' });
        expect(limited.status).toBe(429);
        expect(limited.headers.get('Retry-After')).toBe('570');
        expect(await limited.json()).toEqual({ error: { code: 'rate_limited', message: 'Too many sign-in attempts from this network. Try again in 10 minutes.' } });
        expect((await send(api, '/v1/auth/apple', 'POST', { address: '198.51.100.7' })).status).toBe(400);
        const realIP = await api.request('/v1/auth/apple', { method: 'POST', headers: { 'X-Real-IP': '203.0.113.5' }, body: '{}' });
        expect(realIP.status).toBe(429);
    });

    it('starts a new sign-in window once the previous one ends', async () => {
        vi.stubEnv('RATE_LIMIT_SIGN_IN_MAX', '1');
        vi.stubEnv('RATE_LIMIT_SIGN_IN_WINDOW_SECONDS', '60');
        const api = app();
        expect((await send(api, '/v1/auth/apple', 'POST', { address: '203.0.113.5' })).status).toBe(400);
        expect((await send(api, '/v1/auth/apple', 'POST', { address: '203.0.113.5' })).headers.get('Retry-After')).toBe('30');
        clock += 30000;
        expect((await send(api, '/v1/auth/apple', 'POST', { address: '203.0.113.5' })).status).toBe(400);
    });

    it('limits session refresh, logout and the OAuth callback per client address', async () => {
        vi.stubEnv('RATE_LIMIT_SESSION_MAX', '3');
        const api = app();
        expect((await send(api, '/v1/auth/refresh', 'POST', { address: '203.0.113.9' })).status).toBe(400);
        expect((await send(api, '/v1/auth/logout', 'POST', { address: '203.0.113.9' })).status).toBe(400);
        expect((await api.request('/v1/connections/vercel/oauth/callback', { headers: { 'X-Forwarded-For': '203.0.113.9' } })).status).toBe(400);
        const limited = await send(api, '/v1/auth/refresh', 'POST', { address: '203.0.113.9' });
        expect(limited.status).toBe(429);
        expect((await limited.json()).error.code).toBe('rate_limited');
    });

    it('limits writes per account, without sharing a bucket between accounts, and resets each window', async () => {
        vi.stubEnv('RATE_LIMIT_WRITE_MAX', '2');
        const api = app(), first = await account(), second = await account();
        for (let attempt = 0; attempt < 2; attempt++) {
            expect((await send(api, '/v1/preferences', 'PUT', { token: first.accessToken, body: preferences })).status).toBe(200);
        }
        const limited = await send(api, '/v1/preferences', 'PUT', { token: first.accessToken, body: preferences });
        expect(limited.status).toBe(429);
        expect(limited.headers.get('Retry-After')).toBe('30');
        const fixture = JSON.parse(await readFile(new URL('../../contracts/examples/rate-limited.json', import.meta.url), 'utf8'));
        expect(await limited.json()).toEqual(fixture);
        expect((await send(api, '/v1/preferences', 'PUT', { token: second.accessToken, body: preferences })).status).toBe(200);
        expect((await send(api, '/v1/preferences', 'GET', { token: first.accessToken })).status).toBe(200);
        clock += 30000;
        expect((await send(api, '/v1/preferences', 'PUT', { token: first.accessToken, body: preferences })).status).toBe(200);
    });

    it('applies the write limit to every mutation route before it does any work', async () => {
        vi.stubEnv('RATE_LIMIT_WRITE_MAX', '1');
        const api = app(), owner = await account();
        const exempt = ['POST /v1/auth/apple', 'POST /v1/auth/google', 'POST /v1/auth/refresh', 'POST /v1/auth/logout', 'POST /v1/webhooks/:id', 'DELETE /v1/account'];
        const mutations = [...new Set(api.routes.filter(route => ['POST', 'PUT', 'PATCH', 'DELETE'].includes(route.method))
            .map(route => `${route.method} ${route.path}`))].filter(route => !exempt.includes(route));
        expect(mutations).toContain('POST /v1/builds/:id/actions');
        expect((await send(api, '/v1/preferences', 'PUT', { token: owner.accessToken, body: preferences })).status).toBe(200);
        for (const route of mutations) {
            const [method, path] = route.split(' ') as [string, string];
            const response = await send(api, path.replaceAll(':id', randomUUID()), method, { token: owner.accessToken, body: {} });
            expect(response.status, route).toBe(429);
            expect(response.headers.get('Retry-After'), route).toBe('30');
        }
        expect(providers.validate).not.toHaveBeenCalled();
        expect(providers.action).not.toHaveBeenCalled();
    });

    it('allows five account deletion attempts an hour', async () => {
        const revokeApple = vi.fn(async () => { throw new Error('Apple unavailable'); });
        const api = app({ revokeApple }), owner = await account();
        for (let attempt = 0; attempt < 5; attempt++) expect((await send(api, '/v1/account', 'DELETE', { token: owner.accessToken })).status).toBe(500);
        clock += 600000;
        const limited = await send(api, '/v1/account', 'DELETE', { token: owner.accessToken });
        expect(limited.status).toBe(429);
        expect(limited.headers.get('Retry-After')).toBe('2970');
        expect((await limited.json()).error.message).toBe('Too many account deletion attempts. Try again in 50 minutes.');
        expect(revokeApple).toHaveBeenCalledTimes(5);
    });

    it('removes the account counters when the account is deleted', async () => {
        const api = app({ revokeApple: async () => {} }), owner = await account();
        expect((await send(api, '/v1/preferences', 'PUT', { token: owner.accessToken, body: preferences })).status).toBe(200);
        expect(await counters()).toBe(1);
        expect((await send(api, '/v1/account', 'DELETE', { token: owner.accessToken })).status).toBe(204);
        expect(await counters()).toBe(0);
    });

    it('leaves webhook ingress outside user rate limits', async () => {
        vi.stubEnv('RATE_LIMIT_SIGN_IN_MAX', '1');
        vi.stubEnv('RATE_LIMIT_SESSION_MAX', '1');
        vi.stubEnv('RATE_LIMIT_WRITE_MAX', '1');
        const api = app();
        for (let attempt = 0; attempt < 3; attempt++) {
            expect((await send(api, `/v1/webhooks/${randomUUID()}`, 'POST', { address: '203.0.113.5' })).status).not.toBe(429);
        }
        expect(await counters()).toBe(0);
    });

    it('documents 429 for every rate-limited operation', async () => {
        const spec = JSON.parse(await readFile(new URL('../openapi.yaml', import.meta.url), 'utf8')) as { paths: Record<string, Record<string, { responses?: Record<string, unknown> }>> };
        const limited = [...new Set(app().routes.filter(route => ['POST', 'PUT', 'PATCH', 'DELETE'].includes(route.method) && route.path !== '/v1/webhooks/:id')
            .map(route => `${route.method.toLowerCase()} ${route.path.replaceAll(':id', '{id}')}`))];
        limited.push('get /v1/connections/vercel/oauth/callback');
        for (const operation of limited) {
            const [method, path] = operation.split(' ') as [string, string];
            expect(spec.paths[path]?.[method]?.responses?.['429'], operation).toEqual({ $ref: '#/components/responses/RateLimited' });
        }
    });

    it('reads limits from the environment and rejects invalid values', () => {
        expect(rateLimit('signIn')).toEqual({ max: 20, windowSeconds: 600 });
        expect(rateLimit('session')).toEqual({ max: 120, windowSeconds: 600 });
        expect(rateLimit('write')).toEqual({ max: 120, windowSeconds: 60 });
        expect(rateLimit('accountDeletion')).toEqual({ max: 5, windowSeconds: 3600 });
        vi.stubEnv('RATE_LIMIT_WRITE_MAX', '300');
        vi.stubEnv('RATE_LIMIT_WRITE_WINDOW_SECONDS', '120');
        expect(rateLimit('write')).toEqual({ max: 300, windowSeconds: 120 });
        vi.stubEnv('RATE_LIMIT_WRITE_MAX', '0');
        expect(() => rateLimit('write')).toThrow('RATE_LIMIT_WRITE_MAX must be a positive whole number');
    });

    it('stores digests, not addresses or account IDs, and retention removes expired counters', async () => {
        const api = app(), owner = await account();
        await send(api, '/v1/auth/apple', 'POST', { address: '203.0.113.5' });
        await send(api, '/v1/preferences', 'PUT', { token: owner.accessToken, body: preferences });
        const rows = (await db.query<{ bucket: string }>('SELECT bucket FROM rate_limits')).rows;
        expect(rows).toHaveLength(2);
        for (const { bucket } of rows) {
            expect(bucket).toMatch(/^[0-9a-f]{64}$/);
            expect(bucket).not.toContain('203.0.113.5');
            expect(bucket).not.toContain(owner.id);
        }
        await db.query("UPDATE rate_limits SET expires_at=now()-interval '1 second' WHERE bucket=$1", [rows[0]!.bucket]);
        await db.query("UPDATE rate_limits SET expires_at=now()+interval '1 minute' WHERE bucket=$1", [rows[1]!.bucket]);
        await retainRecentHistory(db);
        expect((await db.query<{ bucket: string }>('SELECT bucket FROM rate_limits')).rows).toEqual([{ bucket: rows[1]!.bucket }]);
    });
});
