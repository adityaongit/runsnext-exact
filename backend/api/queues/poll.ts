import { handleCallback } from '@vercel/queue';
import { z } from 'zod';
import { database } from '../../src/db.js';
import { pollProject } from '../../src/monitor.js';
import { HTTPProviders } from '../../src/providers.js';
export const POST = handleCallback(async message => {
    const { id } = z.object({ id: z.string().uuid() }).parse(message);
    await pollProject(database(), new HTTPProviders(fetch, Date.now() + 240000), id);
}, { retry: (_error, metadata) => metadata.deliveryCount > 5 ? { acknowledge: true } : { afterSeconds: 60 } });
export default { fetch: POST };
