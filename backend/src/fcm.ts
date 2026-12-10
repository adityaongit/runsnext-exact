import { createHash } from 'node:crypto';
import { importPKCS8, SignJWT } from 'jose';
import { sendAPNs } from './apns.js';
import type { Push, PushResult, PushSender } from './types.js';

interface ServiceAccount { project_id: string; client_email: string; private_key: string; private_key_id?: string }
let cached: { value: string; expires: number; credential: string } | undefined;
function serviceAccount(): ServiceAccount {
    // Read directly: required() would turn the JSON's escaped newlines into raw ones and break parsing.
    const json = process.env.FCM_SERVICE_ACCOUNT_JSON;
    if (!json) throw new Error('FCM_SERVICE_ACCOUNT_JSON is required');
    return JSON.parse(json);
}
async function accessToken(account: ServiceAccount) {
    const credential = createHash('sha256').update(JSON.stringify([account.client_email, account.private_key])).digest('hex');
    if (cached?.credential === credential && Date.now() < cached.expires) return cached.value;
    const assertion = await new SignJWT({ scope: 'https://www.googleapis.com/auth/firebase.messaging' })
        .setProtectedHeader({ alg: 'RS256', ...(account.private_key_id ? { kid: account.private_key_id } : {}) })
        .setIssuer(account.client_email).setAudience('https://oauth2.googleapis.com/token').setIssuedAt().setExpirationTime('1h')
        .sign(await importPKCS8(account.private_key, 'RS256'));
    const response = await fetch('https://oauth2.googleapis.com/token', {
        method: 'POST', body: new URLSearchParams({ grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer', assertion }),
        signal: AbortSignal.timeout(15000),
    });
    if (!response.ok) throw new Error(`FCM authorization ${response.status}`);
    const result = await response.json() as { access_token: string; expires_in: number };
    // Renew five minutes before Google's expiry.
    cached = { value: result.access_token, expires: Date.now() + (result.expires_in - 300) * 1000, credential };
    return result.access_token;
}

// The outbox stores the APNs alert shape; Android receives the same title, body, and deep link fields.
export function fcmMessage(push: Push) {
    const { aps, ...fields } = push.payload;
    const alert = aps?.alert as { title?: string; body?: string } | undefined;
    return {
        token: push.token,
        notification: { title: alert?.title ?? '', body: alert?.body ?? '' },
        data: Object.fromEntries(Object.entries(fields).map(([key, value]) => [key, String(value)])),
        android: { priority: 'HIGH', ttl: '3600s' },
    };
}

export async function sendFCM(push: Push): Promise<PushResult> {
    const account = serviceAccount();
    const response = await fetch(`https://fcm.googleapis.com/v1/projects/${encodeURIComponent(account.project_id)}/messages:send`, {
        method: 'POST', headers: { authorization: `Bearer ${await accessToken(account)}`, 'content-type': 'application/json' },
        body: JSON.stringify({ message: fcmMessage(push) }), signal: AbortSignal.timeout(15000),
    });
    if (response.ok) return { status: response.status };
    if (response.status === 401) cached = undefined;
    let reason: string | undefined;
    try {
        const { error } = await response.json() as { error?: { status?: string; details?: { errorCode?: string }[] } };
        reason = error?.details?.find(detail => detail.errorCode)?.errorCode ?? error?.status;
    } catch { reason = 'InvalidFCMResponse'; }
    return { status: response.status, reason };
}

export const sendPush: PushSender = push => push.environment === 'fcm' ? sendFCM(push) : sendAPNs(push);
