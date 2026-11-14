import type { Database } from './storage.js';
import type { ProviderClient } from './providers/contracts.js';
import { pollProject } from './monitor.js';
import { readyPushes } from './notifications.js';
import { expireInterruptedActions } from './actions.js';
import { terminalStatuses } from './types.js';

export type WorkKind = 'poll' | 'push';
export type Enqueue = (kind: WorkKind, id: string, key: string) => Promise<void>;
const workKey = (kind: WorkKind, id: string, minute: number) => `${kind}:${id}:${minute}`;

export async function dispatchPushes(db: Database, enqueue: Enqueue) {
    const minute = Math.floor(Date.now() / 60000);
    const pushes = await readyPushes(db);
    for (const push of pushes) await enqueue('push', push.id, workKey('push', push.id, minute));
    return pushes.length;
}

export async function runPollJob(db: Database, providers: ProviderClient, projectId: string, enqueue: Enqueue) {
    await pollProject(db, providers, projectId);
    // Cron recovers committed outbox entries if publication is interrupted here.
    await dispatchPushes(db, enqueue);
}

export async function dispatch(db: Database, enqueue: Enqueue) {
    const minute = Math.floor(Date.now() / 60000);
    const projects = await db.query<{ id: string }>(`SELECT p.id FROM projects p JOIN connections c ON c.id=p.connection_id
        WHERE p.watched AND NOT c.needs_reconnect AND p.next_poll_at<=now() AND (p.lease_until IS NULL OR p.lease_until<now()) ORDER BY p.next_poll_at LIMIT 200`);
    for (const project of projects.rows) await enqueue('poll', project.id, workKey('poll', project.id, minute));
    const notifications = await dispatchPushes(db, enqueue);
    await expireInterruptedActions(db);
    await db.query("DELETE FROM actions WHERE created_at<now()-interval '30 days'");
    await db.query("DELETE FROM builds WHERE status=ANY($1::text[]) AND observed_at<now()-interval '30 days'", [terminalStatuses]);
    await db.query("DELETE FROM events WHERE occurred_at<now()-interval '30 days'");
    await db.query("DELETE FROM outbox WHERE created_at<now()-interval '30 days'");
    await db.query('DELETE FROM live_activities WHERE expires_at<now()');
    await db.query('DELETE FROM oauth_states WHERE expires_at<now()');
    await db.query('DELETE FROM consumed_apple_tokens WHERE expires_at<now()');
    await db.query('DELETE FROM sessions WHERE expires_at<now()');
    await db.query('DELETE FROM widget_tokens WHERE expires_at<now()');
    return { projects: projects.rows.length, notifications };
}
