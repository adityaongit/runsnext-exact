import { handleCallback, send } from '@vercel/queue';
import { z } from 'zod';
import type { Enqueue, WorkKind } from './jobs.js';
import { RetryWork } from './jobs.js';

const topics: Record<WorkKind, string> = { poll: 'build-notifier-polls', push: 'build-notifier-pushes', event: 'runsnext-provider-events' };
const messageSchema = z.object({ id: z.string().uuid() });

export const enqueue: Enqueue = async (kind, id, key, delaySeconds) => {
    await send(topics[kind], { id }, { idempotencyKey: key, retentionSeconds: kind === 'poll' ? 3600 : 86400, delaySeconds });
};

export function workCallback(handle: (id: string) => Promise<void>) {
    return handleCallback(async message => {
        const { id } = messageSchema.parse(message);
        await handle(id);
    }, { retry: (error, metadata) => metadata.deliveryCount > 12 ? { acknowledge: true } :
        { afterSeconds: error instanceof RetryWork ? Math.max(1, Math.ceil(error.seconds)) : 60 } });
}
