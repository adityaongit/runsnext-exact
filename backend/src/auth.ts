import { randomUUID } from 'node:crypto';
import { createRemoteJWKSet, importPKCS8, jwtVerify, SignJWT, type JWTPayload, type JWTVerifyGetKey } from 'jose';
import type { Database, Query } from './storage.js';
import { one } from './storage.js';
import { decrypt, encrypt, hash, opaqueToken } from './crypto.js';
import { required } from './environment.js';
import { ApiError } from './types.js';

const appleKeys = createRemoteJWKSet(new URL('https://appleid.apple.com/auth/keys'));
const googleKeys = createRemoteJWKSet(new URL('https://www.googleapis.com/oauth2/v3/certs'));
const issuer = 'runsnext';
const audience = 'runsnext';
const signingKey = () => {
    const key = Buffer.from(required('SESSION_SIGNING_KEY'), 'base64');
    if (key.length < 32) throw new Error('SESSION_SIGNING_KEY must contain at least 32 random bytes');
    return key;
};
export async function verifyApple(identityToken: string, nonce: string) {
    const { payload } = await jwtVerify(identityToken, appleKeys, {
        issuer: 'https://appleid.apple.com', audience: required('APPLE_CLIENT_ID'), algorithms: ['RS256'], maxTokenAge: '10m',
    });
    if (!payload.sub || payload.nonce !== hash(nonce)) throw new ApiError(401, 'invalid_identity', 'Apple identity could not be verified.');
    return { subject: payload.sub, expiresAt: new Date((payload.exp ?? 0) * 1000) };
}
// Credential Manager puts the nonce the client passed into the token verbatim, so Google's nonce is compared raw.
// Apple's flow differs: the client passes Apple the SHA-256 digest and sends the server the raw value.
export async function verifyGoogle(identityToken: string, nonce: string, keys: JWTVerifyGetKey = googleKeys) {
    const { payload } = await jwtVerify(identityToken, keys, {
        issuer: ['https://accounts.google.com', 'accounts.google.com'], audience: required('GOOGLE_WEB_CLIENT_ID'), algorithms: ['RS256'], maxTokenAge: '10m',
    });
    if (!payload.sub || payload.nonce !== nonce) throw new ApiError(401, 'invalid_identity', 'Google identity could not be verified.');
    return { subject: payload.sub, expiresAt: new Date((payload.exp ?? 0) * 1000) };
}
async function appleClientSecret() {
    const key = await importPKCS8(required('APPLE_PRIVATE_KEY'), 'ES256');
    return new SignJWT({}).setProtectedHeader({ alg: 'ES256', kid: required('APPLE_KEY_ID') })
        .setIssuer(required('APPLE_TEAM_ID')).setSubject(required('APPLE_CLIENT_ID'))
        .setAudience('https://appleid.apple.com').setIssuedAt().setExpirationTime('5m').sign(key);
}
async function appleRequest(path: string, params: Record<string, string>) {
    const response = await fetch(`https://appleid.apple.com/auth/${path}`, {
        method: 'POST', body: new URLSearchParams({ ...params, client_id: required('APPLE_CLIENT_ID'), client_secret: await appleClientSecret() }),
        signal: AbortSignal.timeout(15000),
    });
    if (!response.ok) throw new ApiError(502, 'apple_unavailable', 'Apple could not complete this request. Try again.');
    return response;
}
export async function exchangeAppleCode(code: string, subject: string, nonce: string) {
    const result = await (await appleRequest('token', { grant_type: 'authorization_code', code })).json() as { refresh_token?: string; id_token?: string };
    if (!result.id_token || (await verifyApple(result.id_token, nonce)).subject !== subject) throw new ApiError(401, 'invalid_identity', 'Apple authorization does not match this account.');
    if (!result.refresh_token) throw new ApiError(502, 'apple_unavailable', 'Apple did not provide an account token.');
    return result.refresh_token;
}
export async function revokeAppleToken(token: string) {
    await appleRequest('revoke', { token, token_type_hint: 'refresh_token' });
}
async function issue(db: Query, accountId: string, sessionId = randomUUID()) {
    const refreshToken = opaqueToken();
    await db.query('INSERT INTO sessions(id,account_id,refresh_hash,expires_at) VALUES($1,$2,$3,$4)',
        [sessionId, accountId, hash(refreshToken), new Date(Date.now() + 30 * 86400000)]);
    const accessToken = await new SignJWT({ sid: sessionId }).setProtectedHeader({ alg: 'HS256' })
        .setIssuer(issuer).setAudience(audience).setSubject(accountId).setIssuedAt().setExpirationTime('15m').sign(signingKey());
    return { accessToken, refreshToken };
}
export type IdentityProvider = 'apple' | 'google';
// Apple accounts keep an Apple refresh token so deletion can revoke it; Google accounts have nothing to revoke.
export async function login(db: Database, identityToken: string, identity: { subject: string; expiresAt: Date }, appleRefresh?: string, provider: IdentityProvider = 'apple') {
    return db.transaction(async tx => {
        const consumed = await tx.query(`INSERT INTO consumed_${provider}_tokens(hash,expires_at) VALUES($1,$2) ON CONFLICT DO NOTHING RETURNING hash`, [hash(identityToken), identity.expiresAt]);
        if (!consumed.rows.length) throw new ApiError(401, 'replayed_identity', `Please sign in with ${provider === 'apple' ? 'Apple' : 'Google'} again.`);
        const accountId = randomUUID(), subject = `${provider}_subject`;
        const account = await one<{ id: string; apple_refresh_token: string | null }>(tx,
            `INSERT INTO accounts(id,${subject}) VALUES($1,$2) ON CONFLICT(${subject}) DO UPDATE SET ${subject}=EXCLUDED.${subject} RETURNING id,apple_refresh_token`, [accountId, identity.subject]);
        if (!account) throw new Error('Unable to create account');
        if (appleRefresh) await tx.query('UPDATE accounts SET apple_refresh_token=$1 WHERE id=$2', [encrypt(appleRefresh, `apple:${account.id}`), account.id]);
        else if (provider === 'apple' && !account.apple_refresh_token) throw new ApiError(422, 'authorization_code_required', 'Sign in again to authorize your account.');
        return issue(tx, account.id);
    });
}
export async function refresh(db: Database, token: string) {
    return db.transaction(async tx => {
        const session = await one<{ id: string; account_id: string }>(tx,
            'UPDATE sessions SET revoked_at=now() WHERE refresh_hash=$1 AND revoked_at IS NULL AND expires_at>now() RETURNING id,account_id', [hash(token)]);
        if (!session) throw new ApiError(401, 'session_expired', 'Please sign in again.');
        return issue(tx, session.account_id);
    });
}
export async function authenticate(db: Database, token: string) {
    const key = signingKey();
    let payload: JWTPayload;
    try {
        ({ payload } = await jwtVerify(token, key, { issuer, audience, algorithms: ['HS256'] }));
    } catch {
        throw new ApiError(401, 'session_expired', 'Please sign in again.');
    }
    const session = await one<{ account_id: string }>(db,
        'SELECT account_id FROM sessions WHERE id=$1 AND account_id=$2 AND revoked_at IS NULL AND expires_at>now()', [payload.sid, payload.sub]);
    if (!session) throw new ApiError(401, 'session_expired', 'Please sign in again.');
    return session.account_id;
}
export async function deleteAccount(db: Database, accountId: string, revoke = revokeAppleToken, release?: () => Promise<void>) {
    const account = await one<{ apple_refresh_token: string | null }>(db, 'SELECT apple_refresh_token FROM accounts WHERE id=$1', [accountId]);
    if (account?.apple_refresh_token) await revoke(decrypt(account.apple_refresh_token, `apple:${accountId}`));
    // Shared webhook sources are released while this account's tokens can still remove what they registered.
    await release?.();
    await db.query('DELETE FROM accounts WHERE id=$1', [accountId]);
}
