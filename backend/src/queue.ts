import { handleCallback, send } from '@vercel/queue';
import { z } from 'zod';
import type { Enqueue, WorkKind } from './jobs.js';

const topics: Record<WorkKind, string> = { poll: 'build-notifier-polls', push: 'build-notifier-pushes' };
const messageSchema = z.object({ id: z.string().uuid() });

export const enqueue: Enqueue = async (kind, id, key) => {
    await send(topics[kind], { id }, { idempotencyKey: key, retentionSeconds: 3600 });
};

export function workCallback(handle: (id: string) => Promise<void>) {
    return handleCallback(async message => {
        const { id } = messageSchema.parse(message);
        await handle(id);
    }, { retry: (_error, metadata) => metadata.deliveryCount > 5 ? { acknowledge: true } : { afterSeconds: 60 } });
}
