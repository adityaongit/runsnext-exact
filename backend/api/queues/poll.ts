import { handleCallback, send } from '@vercel/queue';
import { z } from 'zod';
import { database } from '../../src/db.js';
import { dispatchPushes, pollProject } from '../../src/monitor.js';
import { HTTPProviders } from '../../src/providers.js';
export const POST = handleCallback(async message => {
    const { id } = z.object({ id: z.string().uuid() }).parse(message);
    await pollProject(database(), new HTTPProviders(fetch, Date.now() + 240000), id);
    // Publish committed alerts immediately; cron remains the recovery path.
    await dispatchPushes(database(), async (_kind, pushId, key) => {
        await send('build-notifier-pushes', { id: pushId }, { idempotencyKey: key, retentionSeconds: 3600 });
    });
}, { retry: (_error, metadata) => metadata.deliveryCount > 5 ? { acknowledge: true } : { afterSeconds: 60 } });
export default { fetch: POST };
