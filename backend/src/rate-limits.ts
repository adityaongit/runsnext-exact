import { createHmac, hkdfSync } from 'node:crypto';
import type { Context } from 'hono';
import type { Query } from './storage.js';
import { one } from './storage.js';
import { required } from './environment.js';
import { ApiError } from './types.js';

type Subject = 'address' | 'account';
interface Policy { env: string; max: number; windowSeconds: number; subject: Subject; message: string }

// Defaults; each can be replaced with <env>_MAX and <env>_WINDOW_SECONDS.
export const rateLimitPolicies = {
    signIn: { env: 'RATE_LIMIT_SIGN_IN', max: 20, windowSeconds: 600, subject: 'address', message: 'Too many sign-in attempts from this network.' },
    session: { env: 'RATE_LIMIT_SESSION', max: 120, windowSeconds: 600, subject: 'address', message: 'Too many session requests from this network.' },
    write: { env: 'RATE_LIMIT_WRITE', max: 120, windowSeconds: 60, subject: 'account', message: 'Too many changes in a short time.' },
    accountDeletion: { env: 'RATE_LIMIT_ACCOUNT_DELETION', max: 5, windowSeconds: 3600, subject: 'account', message: 'Too many account deletion attempts.' },
} as const satisfies Record<string, Policy>;
export type RateLimitName = keyof typeof rateLimitPolicies;

function positiveInteger(name: string, fallback: number) {
    const value = process.env[name]?.trim();
    if (!value) return fallback;
    if (!/^[1-9][0-9]*$/.test(value)) throw new Error(`${name} must be a positive whole number`);
    return Number(value);
}

export function rateLimit(name: RateLimitName) {
    const policy = rateLimitPolicies[name];
    return {
        max: positiveInteger(`${policy.env}_MAX`, policy.max),
        windowSeconds: positiveInteger(`${policy.env}_WINDOW_SECONDS`, policy.windowSeconds),
    };
}

// Vercel replaces x-forwarded-for with the connecting client's address; x-real-ip carries the same value.
export function clientAddress(c: Context) {
    return c.req.header('x-forwarded-for')?.split(',')[0]?.trim() || c.req.header('x-real-ip')?.trim() || 'unknown';
}

let digestKey: { source: string; key: Buffer } | undefined;
function bucket(name: RateLimitName, subject: string) {
    const source = required('CREDENTIAL_ENCRYPTION_KEY');
    if (digestKey?.source !== source) {
        digestKey = { source, key: Buffer.from(hkdfSync('sha256', Buffer.from(source, 'base64'), '', 'runsnext rate-limit bucket', 32)) };
    }
    return createHmac('sha256', digestKey.key).update(`${name}:${subject}`).digest('hex');
}

function wait(seconds: number) {
    if (seconds < 60) return seconds === 1 ? '1 second' : `${seconds} seconds`;
    const minutes = Math.ceil(seconds / 60);
    return minutes === 1 ? '1 minute' : `${minutes} minutes`;
}

export async function consumeRateLimit(db: Query, name: RateLimitName, subject: string, now = Date.now()) {
    const { max, windowSeconds } = rateLimit(name);
    const windowMilliseconds = windowSeconds * 1000;
    const start = Math.floor(now / windowMilliseconds) * windowMilliseconds;
    // One atomic statement per request; a request from an instance whose clock is behind the saved window is not counted.
    const counter = await one<{ hits: number }>(db, `INSERT INTO rate_limits(bucket,window_start,hits,expires_at) VALUES($1,$2,1,$3)
        ON CONFLICT(bucket) DO UPDATE SET
            hits=CASE WHEN rate_limits.window_start=EXCLUDED.window_start THEN rate_limits.hits+1 ELSE 1 END,
            window_start=EXCLUDED.window_start,expires_at=EXCLUDED.expires_at
        WHERE rate_limits.window_start<=EXCLUDED.window_start
        RETURNING hits`, [bucket(name, subject), new Date(start), new Date(start + windowMilliseconds)]);
    if (!counter || counter.hits <= max) return;
    const retryAfter = Math.max(1, Math.ceil((start + windowMilliseconds - now) / 1000));
    throw new ApiError(429, 'rate_limited', `${rateLimitPolicies[name].message} Try again in ${wait(retryAfter)}.`, retryAfter);
}

export async function forgetAccountRateLimits(db: Query, accountId: string) {
    const names = (Object.keys(rateLimitPolicies) as RateLimitName[]).filter(name => rateLimitPolicies[name].subject === 'account');
    await db.query('DELETE FROM rate_limits WHERE bucket=ANY($1::text[])', [names.map(name => bucket(name, accountId))]);
}
