import { randomUUID } from 'node:crypto';
import { readFile } from 'node:fs/promises';
import { PGlite } from '@electric-sql/pglite';
import { createLocalJWKSet, exportJWK, exportPKCS8, generateKeyPair, jwtVerify, SignJWT } from 'jose';
import { afterAll, afterEach, beforeAll, beforeEach, describe, expect, it, vi } from 'vitest';
import { createApp } from '../src/app.js';
import type { Database } from '../src/storage.js';
import { one } from '../src/storage.js';
import { authenticate, login, verifyGoogle } from '../src/auth.js';
import { deliverPush } from '../src/notifications.js';
import { fcmMessage, sendFCM, sendPush } from '../src/fcm.js';
import { sendAPNs } from '../src/apns.js';
import { migrations } from '../src/migrations.js';
import type { ProviderClient } from '../src/providers/contracts.js';
import type { Push } from '../src/types.js';

vi.mock('../src/apns.js', () => ({ sendAPNs: vi.fn(async () => ({ status: 200 })) }));

let pg: PGlite, db: Database;
let google: Awaited<ReturnType<typeof generateKeyPair>>, keys: ReturnType<typeof createLocalJWKSet>;
let serviceKey: Awaited<ReturnType<typeof generateKeyPair>>, serviceAccount: string;
const providers = { validate: vi.fn(), projects: vi.fn(), builds: vi.fn(), detail: vi.fn(), action: vi.fn() } as unknown as ProviderClient;
const clientId = 'runsnext-web.apps.googleusercontent.com', nonce = 'raw-nonce-0123456789';
beforeAll(async () => {
    process.env.CREDENTIAL_ENCRYPTION_KEY = Buffer.alloc(32, 7).toString('base64');
    process.env.SESSION_SIGNING_KEY = Buffer.alloc(32, 9).toString('base64');
    pg = new PGlite();
    for (const migration of await migrations()) await pg.exec(migration.sql);
    db = { query: (sql, values) => pg.query(sql, values), transaction: body => pg.transaction(tx => body({ query: (sql, values) => tx.query(sql, values) })) };
    google = await generateKeyPair('RS256', { extractable: true });
    keys = createLocalJWKSet({ keys: [{ ...await exportJWK(google.publicKey), kid: 'google-1', alg: 'RS256' }] });
    serviceKey = await generateKeyPair('RS256', { extractable: true });
    serviceAccount = JSON.stringify({ project_id: 'runsnext-test', client_email: 'push@runsnext-test.iam.gserviceaccount.com',
        private_key: await exportPKCS8(serviceKey.privateKey), private_key_id: 'service-1' });
});
beforeEach(async () => {
    await pg.exec('TRUNCATE accounts,consumed_apple_tokens,consumed_google_tokens CASCADE');
    vi.stubEnv('GOOGLE_WEB_CLIENT_ID', clientId);
    vi.stubEnv('FCM_SERVICE_ACCOUNT_JSON', serviceAccount);
    vi.clearAllMocks();
});
afterEach(() => { vi.unstubAllEnvs(); vi.unstubAllGlobals(); });
afterAll(async () => pg.close());

function googleToken(claims: Record<string, unknown> = {}, issuer = 'https://accounts.google.com') {
    return new SignJWT({ nonce, ...claims }).setProtectedHeader({ alg: 'RS256', kid: 'google-1' })
        .setIssuer(issuer).setAudience(clientId).setSubject('google-subject-1').setIssuedAt().setExpirationTime('1h').sign(google.privateKey);
}
const app = (deps: Partial<Parameters<typeof createApp>[0]> = {}) =>
    createApp({ db, providers, verifyGoogle: (token, raw) => verifyGoogle(token, raw, keys), ...deps });
function send(target: ReturnType<typeof createApp>, path: string, method: string, body: unknown, token?: string) {
    return target.request(path, { method, headers: { 'Content-Type': 'application/json', ...(token ? { Authorization: `Bearer ${token}` } : {}) }, body: JSON.stringify(body) });
}
function push(overrides: Partial<Push> = {}): Push {
    const buildId = randomUUID();
    return { id: randomUUID(), account_id: 'account', target_id: 'pixel', target_kind: 'device', token: 'fcm-token:APA91b_example-1',
        environment: 'fcm', attempts: 1, payload: { aps: { alert: { title: 'demo: failed', body: 'main' }, sound: 'default', 'thread-id': 'project' },
            buildId, url: `runsnext://build?id=${buildId}` }, ...overrides };
}
// Answers Google's token endpoint, then each FCM send with the given response.
function stubGoogle(fcm: () => Response = () => Response.json({ name: 'projects/runsnext-test/messages/1' })) {
    const calls: { url: string; init: RequestInit }[] = [];
    vi.stubGlobal('fetch', vi.fn(async (url: string, init: RequestInit) => {
        calls.push({ url, init });
        return url === 'https://oauth2.googleapis.com/token' ? Response.json({ access_token: 'google-access', expires_in: 3600 }) : fcm();
    }));
    return calls;
}

describe('Google sign-in', () => {
    it('verifies issuer, audience, and the raw nonce', async () => {
        expect(await verifyGoogle(await googleToken(), nonce, keys)).toMatchObject({ subject: 'google-subject-1' });
        expect(await verifyGoogle(await googleToken({}, 'accounts.google.com'), nonce, keys)).toMatchObject({ subject: 'google-subject-1' });
        await expect(verifyGoogle(await googleToken({}, 'https://evil.example.com'), nonce, keys)).rejects.toThrow();
        await expect(verifyGoogle(await googleToken({ nonce: 'other-nonce-0123456789' }), nonce, keys)).rejects.toMatchObject({ code: 'invalid_identity' });
        await expect(verifyGoogle(await googleToken(), 'other-nonce-0123456789', keys)).rejects.toMatchObject({ code: 'invalid_identity' });
        vi.stubEnv('GOOGLE_WEB_CLIENT_ID', 'another-app.apps.googleusercontent.com');
        await expect(verifyGoogle(await googleToken(), nonce, keys)).rejects.toThrow('"aud"');
    });

    it('creates a Google account without an Apple token, rejects replay, and deletes without Apple revocation', async () => {
        const api = app({ revokeApple: vi.fn(async () => {}) }), identityToken = await googleToken();
        const first = await send(api, '/v1/auth/google', 'POST', { identityToken, nonce });
        expect(first.status).toBe(200);
        const session = await first.json() as { accessToken: string; refreshToken: string };
        expect(Object.keys(session).sort()).toEqual(['accessToken', 'refreshToken']);
        const accountId = await authenticate(db, session.accessToken);
        expect(await one(db, 'SELECT apple_subject,google_subject,apple_refresh_token FROM accounts WHERE id=$1', [accountId]))
            .toEqual({ apple_subject: null, google_subject: 'google-subject-1', apple_refresh_token: null });
        const replay = await send(api, '/v1/auth/google', 'POST', { identityToken, nonce });
        expect(replay.status).toBe(401);
        expect((await replay.json()).error.code).toBe('replayed_identity');
        const again = await send(api, '/v1/auth/google', 'POST', { identityToken: await googleToken({ jti: 'second' }), nonce });
        expect(await authenticate(db, (await again.json()).accessToken)).toBe(accountId);
        expect((await send(api, '/v1/auth/google', 'POST', { identityToken: await googleToken({ jti: 'third' }), nonce: 'wrong-nonce-0123456789' })).status).toBe(401);
        const revokeApple = vi.fn(async () => {});
        expect((await app({ revokeApple }).request('/v1/account', { method: 'DELETE', headers: { Authorization: `Bearer ${session.accessToken}` } })).status).toBe(204);
        expect(revokeApple).not.toHaveBeenCalled();
        expect((await db.query('SELECT id FROM accounts')).rows).toHaveLength(0);
    });

    it('keeps Apple sign-in unchanged and separate from Google accounts', async () => {
        const identity = { subject: 'shared-subject', expiresAt: new Date(Date.now() + 600000) };
        await expect(login(db, 'apple-token', identity)).rejects.toMatchObject({ status: 422, code: 'authorization_code_required' });
        const apple = await authenticate(db, (await login(db, 'apple-token-2', identity, 'apple-refresh')).accessToken);
        await expect(login(db, 'apple-token-2', identity, 'apple-refresh')).rejects.toMatchObject({ code: 'replayed_identity', message: 'Please sign in with Apple again.' });
        const googleAccount = await authenticate(db, (await login(db, 'apple-token-2', identity, undefined, 'google')).accessToken);
        expect(googleAccount).not.toBe(apple);
        expect(await one(db, 'SELECT apple_subject,google_subject FROM accounts WHERE id=$1', [apple])).toEqual({ apple_subject: 'shared-subject', google_subject: null });
        await expect(db.query('INSERT INTO accounts(id) VALUES($1)', [randomUUID()])).rejects.toThrow();
        await expect(db.query('INSERT INTO accounts(id,apple_subject,google_subject) VALUES($1,$2,$3)', [randomUUID(), 'a', 'g'])).rejects.toThrow();
    });
});

describe('FCM registration and delivery', () => {
    it('accepts FCM device tokens, keeps the hex rule for APNs, and keeps Live Activities Apple-only', async () => {
        const session = await login(db, randomUUID(), { subject: randomUUID(), expiresAt: new Date(Date.now() + 600000) }, undefined, 'google');
        const api = app(), put = (path: string, body: unknown) => send(api, path, 'PUT', body, session.accessToken);
        const fcmToken = 'dXk3:APA91bH_example-token-0123456789';
        expect((await put('/v1/devices', { deviceId: 'pixel', environment: 'fcm', token: fcmToken })).status).toBe(204);
        expect(await one(db, 'SELECT token,environment FROM devices WHERE id=$1', ['pixel'])).toEqual({ token: fcmToken, environment: 'fcm' });
        expect((await put('/v1/devices', { deviceId: 'pixel', environment: 'fcm', token: 'short' })).status).toBe(400);
        expect((await put('/v1/devices', { deviceId: 'pixel', environment: 'fcm', token: 'has spaces in it 0123456789' })).status).toBe(400);
        expect((await put('/v1/devices', { deviceId: 'phone', environment: 'sandbox', token: fcmToken })).status).toBe(400);
        expect((await put('/v1/devices', { deviceId: 'phone', environment: 'sandbox', token: 'a'.repeat(64) })).status).toBe(204);
        expect((await put(`/v1/live-activities/one`, { buildId: randomUUID(), environment: 'fcm', token: fcmToken })).status).toBe(400);
        await expect(db.query('INSERT INTO live_activities(id,account_id,build_id,token,environment) SELECT $1,account_id,$2,token,$3 FROM devices LIMIT 1',
            ['one', randomUUID(), 'fcm'])).rejects.toThrow();
    });

    it('routes FCM registrations to FCM with a cached access token and others to APNs', async () => {
        const calls = stubGoogle(), first = push();
        expect(await sendPush(first)).toEqual({ status: 200 });
        expect(await sendPush(push())).toEqual({ status: 200 });
        expect(calls.map(call => call.url)).toEqual(['https://oauth2.googleapis.com/token',
            'https://fcm.googleapis.com/v1/projects/runsnext-test/messages:send', 'https://fcm.googleapis.com/v1/projects/runsnext-test/messages:send']);
        const assertion = new URLSearchParams(calls[0]!.init.body as URLSearchParams).get('assertion')!;
        const { payload } = await jwtVerify(assertion, serviceKey.publicKey, { issuer: 'push@runsnext-test.iam.gserviceaccount.com', audience: 'https://oauth2.googleapis.com/token' });
        expect(payload.scope).toBe('https://www.googleapis.com/auth/firebase.messaging');
        expect((calls[1]!.init.headers as Record<string, string>).authorization).toBe('Bearer google-access');
        expect(JSON.parse(calls[1]!.init.body as string)).toEqual({ message: fcmMessage(first) });
        expect(sendAPNs).not.toHaveBeenCalled();
        await sendPush(push({ environment: 'sandbox', token: 'a'.repeat(64) }));
        expect(sendAPNs).toHaveBeenCalledTimes(1);
        expect(calls).toHaveLength(3);
    });

    it('matches the shared FCM message fixture', async () => {
        const fixture = JSON.parse(await readFile(new URL('../../contracts/examples/fcm-message.json', import.meta.url), 'utf8'));
        const buildId = fixture.message.data.buildId;
        const message = fcmMessage(push({ token: fixture.message.token, payload: {
            aps: { alert: { title: 'demo: failed', body: 'main' }, sound: 'default', 'thread-id': 'project' }, buildId, url: `runsnext://build?id=${buildId}` } }));
        expect({ message }).toEqual(fixture);
    });

    it('removes an unregistered FCM device and retries other failures', async () => {
        const accountId = (await one<{ id: string }>(db, 'INSERT INTO accounts(id,google_subject) VALUES($1,$2) RETURNING id', [randomUUID(), 'g-1']))!.id;
        const token = 'fcm-token:APA91b_example-1', queue = async () => {
            const id = randomUUID();
            await db.query("INSERT INTO outbox(id,account_id,target_id,target_kind,token,environment,payload) VALUES($1,$2,'pixel','device',$3,'fcm',$4)",
                [id, accountId, token, JSON.stringify(push().payload)]);
            return id;
        };
        await db.query("INSERT INTO devices(id,account_id,token,environment) VALUES('pixel',$1,$2,'fcm')", [accountId, token]);
        stubGoogle(() => Response.json({ error: { code: 503, status: 'UNAVAILABLE' } }, { status: 503 }));
        const retried = await queue();
        expect(await deliverPush(db, retried, sendFCM)).toBeGreaterThan(0);
        expect(await one(db, 'SELECT delivered_at,last_error FROM outbox WHERE id=$1', [retried])).toEqual({ delivered_at: null, last_error: 'UNAVAILABLE' });
        stubGoogle(() => Response.json({ error: { code: 404, status: 'NOT_FOUND',
            details: [{ '@type': 'type.googleapis.com/google.firebase.fcm.v1.FcmError', errorCode: 'UNREGISTERED' }] } }, { status: 404 }));
        const removed = await queue();
        expect(await deliverPush(db, removed, sendFCM)).toBeUndefined();
        expect((await db.query('SELECT id FROM devices')).rows).toHaveLength(0);
        expect(await one(db, 'SELECT last_error FROM outbox WHERE id=$1 AND delivered_at IS NOT NULL', [removed])).toEqual({ last_error: 'UNREGISTERED' });
    });
});
