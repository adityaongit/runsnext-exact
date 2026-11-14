import { randomUUID } from 'node:crypto';
import type { Database, Query } from './storage.js';
import { one } from './storage.js';
import { terminal, type Build, type Preferences, type Push, type PushEnvironment, type PushPayload, type PushSender, type Status } from './types.js';

type Registration = { id: string; token: string; environment: PushEnvironment };

const alertPreferences: Partial<Record<Status, keyof Preferences>> = { success: 'success', failed: 'failure', approval: 'approval', running: 'started' };
export function wantsAlert(status: Status, preferences: Preferences) {
    const preference = alertPreferences[status];
    return preference ? preferences[preference] : false;
}

export function livePayload(build: Build, timestamp: number) {
    const done = terminal(build.status);
    return { aps: { timestamp, event: done ? 'end' : 'update',
        'content-state': { status: build.status, branch: build.branch, projectName: build.projectName, updatedAt: timestamp },
        ...(done ? { 'dismissal-date': timestamp + 1800 } : { 'stale-date': timestamp + 180 }),
    } };
}

async function outbox(tx: Query, accountId: string, eventId: string | null, target: Registration, kind: Push['target_kind'], payload: PushPayload) {
    await tx.query('INSERT INTO outbox(id,account_id,event_id,target_id,target_kind,token,environment,payload) VALUES($1,$2,$3,$4,$5,$6,$7,$8) ON CONFLICT DO NOTHING',
        [randomUUID(), accountId, eventId, target.id, kind, target.token, target.environment, JSON.stringify(payload)]);
}

export async function notifyBuild(tx: Query, build: Build, accountId: string, eventId: string | null, preferences: Preferences, observedAt: Date) {
    if (eventId && wantsAlert(build.status, preferences)) {
        const devices = await tx.query<Registration>('SELECT id,token,environment FROM devices WHERE account_id=$1', [accountId]);
        for (const device of devices.rows) {
            await outbox(tx, accountId, eventId, device, 'device', {
                aps: { alert: { title: `${build.projectName}: ${build.status}`, body: build.branch }, sound: 'default', 'thread-id': build.projectId },
                buildId: build.id, url: `buildnotifier://build?id=${encodeURIComponent(build.id)}`,
            });
        }
    }
    const activities = await tx.query<Registration>('SELECT id,token,environment FROM live_activities WHERE build_id=$1 AND expires_at>now()', [build.id]);
    for (const activity of activities.rows) {
        await outbox(tx, accountId, eventId, activity, 'activity', livePayload(build, Math.floor(observedAt.getTime() / 1000)));
    }
}

export async function readyPushes(db: Query) {
    return (await db.query<{ id: string }>('SELECT id FROM outbox WHERE delivered_at IS NULL AND attempts<10 AND next_attempt_at<=now() AND (lease_until IS NULL OR lease_until<now()) ORDER BY next_attempt_at LIMIT 500')).rows;
}

export async function deliverPush(db: Database, id: string, send: PushSender) {
    const push = await one<Push>(db, `UPDATE outbox SET lease_until=now()+interval '1 minute',attempts=attempts+1
        WHERE id=$1 AND delivered_at IS NULL AND attempts<10 AND next_attempt_at<=now() AND (lease_until IS NULL OR lease_until<now()) RETURNING *`, [id]);
    if (!push) return;
    // Registrations can be removed or rotated after this push was queued.
    const table = push.target_kind === 'activity' ? 'live_activities' : 'devices';
    const target = await one(db, `SELECT id FROM ${table} WHERE id=$1 AND account_id=$2 AND token=$3 AND environment=$4`, [push.target_id, push.account_id, push.token, push.environment]);
    if (!target) {
        await db.query('UPDATE outbox SET delivered_at=now(),lease_until=NULL WHERE id=$1', [id]);
        return;
    }
    try {
        const result = await send(push);
        const invalid = result.status === 410 || ['BadDeviceToken', 'Unregistered', 'DeviceTokenNotForTopic'].includes(result.reason ?? '');
        if (result.status === 200 || invalid) {
            await db.transaction(async tx => {
                await tx.query('UPDATE outbox SET delivered_at=now(),lease_until=NULL,last_error=$2 WHERE id=$1', [id, result.reason ?? null]);
                if (invalid || (push.target_kind === 'activity' && push.payload.aps?.event === 'end')) {
                    await tx.query(`DELETE FROM ${table} WHERE id=$1 AND account_id=$2 AND token=$3`, [push.target_id, push.account_id, push.token]);
                }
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
