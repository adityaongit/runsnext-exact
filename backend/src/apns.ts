import http2 from 'node:http2';
import { importPKCS8, SignJWT } from 'jose';
import { required } from './environment.js';
import type { Push, PushResult } from './types.js';

let jwt: { value: string; created: number } | undefined;
async function token() {
    if (jwt && Date.now() - jwt.created < 45 * 60000) return jwt.value;
    const key = await importPKCS8(required('APNS_PRIVATE_KEY'), 'ES256');
    const value = await new SignJWT({}).setProtectedHeader({ alg: 'ES256', kid: required('APNS_KEY_ID') })
        .setIssuer(required('APPLE_TEAM_ID')).setIssuedAt().sign(key);
    jwt = { value, created: Date.now() };
    return value;
}
export async function sendAPNs(push: Push): Promise<PushResult> {
    const authorization = `bearer ${await token()}`;
    const bundle = required('APNS_BUNDLE_ID');
    const host = push.environment === 'sandbox' ? 'api.sandbox.push.apple.com' : 'api.push.apple.com';
    return new Promise((resolve, reject) => {
        const client = http2.connect(`https://${host}`);
        let settled = false;
        const finish = (error?: Error, result?: PushResult) => {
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
