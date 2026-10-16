import http2 from 'node:http2';
import { importPKCS8, SignJWT } from 'jose';
import type { Database } from './db.js';
import { one } from './db.js';
import { required } from './crypto.js';

export interface Push {
    id: string; account_id: string; target_id: string; target_kind: 'device' | 'activity';
    token: string; environment: 'sandbox' | 'production'; payload: Record<string, any>; attempts: number;
}
let jwt: { value: string; created: number } | undefined;
async function token() {
    if (jwt && Date.now() - jwt.created < 45 * 60000) return jwt.value;
    const key = await importPKCS8(required('APNS_PRIVATE_KEY'), 'ES256');
    const value = await new SignJWT({}).setProtectedHeader({ alg: 'ES256', kid: required('APNS_KEY_ID') })
        .setIssuer(required('APPLE_TEAM_ID')).setIssuedAt().sign(key);
    jwt = { value, created: Date.now() };
    return value;
}
export async function sendAPNs(push: Push): Promise<{ status: number; reason?: string }> {
    const authorization = `bearer ${await token()}`;
    const bundle = required('APNS_BUNDLE_ID');
    const host = push.environment === 'sandbox' ? 'api.sandbox.push.apple.com' : 'api.push.apple.com';
    return new Promise((resolve, reject) => {
        const client = http2.connect(`https://${host}`);
        let settled = false;
        const finish = (error?: Error, result?: { status: number; reason?: string }) => {
            if (settled) return;
            settled = true;
            client.destroy();
            if (error) reject(error); else resolve(result!);
        };
        client.on('error', error => finish(error));
        client.setTimeout(15000, () => finish(new Error('APNs timeout')));
        const request = client.request({ ':method': 'POST', ':path': `/3/device/${push.token}`, authorization,
            'apns-topic': push.target_kind === 'activity' ? `${bundle}.push-type.liveactivity` : bundle,
            'apns-push-type': push.target_kind === 'activity' ? 'liveactivity' : 'alert',
            'apns-priority': push.target_kind === 'activity' && push.payload.aps?.event !== 'end' ? '5' : '10',
            'apns-id': push.id,
            'apns-collapse-id': push.target_kind === 'activity' ? push.target_id : push.id,
            'apns-expiration': String(Math.floor(Date.now() / 1000) + 3600),
        });
        let status = 500, body = '';
        request.on('response', headers => { status = Number(headers[':status']); });
        request.on('data', data => { body += data.toString(); });
        request.on('error', error => finish(error));
        request.on('end', () => {
            let reason: string | undefined;
            try { reason = body ? JSON.parse(body).reason : undefined; } catch { reason = 'InvalidAPNsResponse'; }
            finish(undefined, { status, reason });
        });
        request.end(JSON.stringify(push.payload));
    });
}
export async function deliverPush(db: Database, id: string, send = sendAPNs) {
    const push = await one<Push>(db, `UPDATE outbox SET lease_until=now()+interval '1 minute',attempts=attempts+1
        WHERE id=$1 AND delivered_at IS NULL AND attempts<10 AND next_attempt_at<=now() AND (lease_until IS NULL OR lease_until<now()) RETURNING *`, [id]);
    if (!push) return;
    // Disconnect, logout, and token rotation can invalidate a queued registration.
    const table = push.target_kind === 'activity' ? 'live_activities' : 'devices';
    const target = await one(db, `SELECT id FROM ${table} WHERE id=$1 AND account_id=$2 AND token=$3 AND environment=$4`, [push.target_id, push.account_id, push.token, push.environment]);
    if (!target) { await db.query('UPDATE outbox SET delivered_at=now(),lease_until=NULL WHERE id=$1', [id]); return; }
    try {
        const result = await send(push);
        const invalid = result.status === 410 || ['BadDeviceToken', 'Unregistered', 'DeviceTokenNotForTopic'].includes(result.reason ?? '');
        if (result.status === 200 || invalid) {
            await db.transaction(async tx => {
                await tx.query('UPDATE outbox SET delivered_at=now(),lease_until=NULL,last_error=$2 WHERE id=$1', [id, result.reason ?? null]);
                if (invalid || (push.target_kind === 'activity' && push.payload.aps?.event === 'end'))
                    await tx.query(`DELETE FROM ${table} WHERE id=$1 AND account_id=$2 AND token=$3`, [push.target_id, push.account_id, push.token]);
            });
            return;
        }
        throw new Error(result.reason ?? `APNs ${result.status}`);
    } catch (error) {
        const delay = Math.min(3600, 30 * 2 ** Math.min(push.attempts, 7));
        await db.query('UPDATE outbox SET lease_until=NULL,last_error=$2,next_attempt_at=$3 WHERE id=$1', [id,
            error instanceof Error ? error.message.slice(0, 120) : 'Delivery failed', new Date(Date.now() + delay * 1000)]);
    }
}
