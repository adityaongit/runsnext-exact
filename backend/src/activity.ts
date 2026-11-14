import { z } from 'zod';
import type { Query } from './storage.js';
import { ApiError } from './types.js';

export async function activityPage(db: Query, accountId: string, cursor?: string) {
    let before = new Date('9999-01-01'), beforeId = 'ffffffff-ffff-ffff-ffff-ffffffffffff';
    if (cursor) {
        try {
            const parsed = z.object({ time: z.string().datetime(), id: z.string().uuid() }).parse(JSON.parse(Buffer.from(cursor, 'base64url').toString()));
            before = new Date(parsed.time);
            beforeId = parsed.id;
        } catch { throw new ApiError(400, 'invalid_cursor', 'Invalid activity cursor.'); }
    }
    const rows = (await db.query<{ id: string; occurred_at: Date; data: unknown }>('SELECT id,occurred_at,data FROM events WHERE account_id=$1 AND (occurred_at,id)<($2,$3::uuid) ORDER BY occurred_at DESC,id DESC LIMIT 51', [accountId, before, beforeId])).rows;
    const page = rows.slice(0, 50), last = page.at(-1);
    return { items: page.map(row => row.data), ...(rows.length > 50 && last ? { nextCursor: Buffer.from(JSON.stringify({ time: new Date(last.occurred_at).toISOString(), id: last.id })).toString('base64url') } : {}) };
}
