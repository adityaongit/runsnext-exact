import { handleCallback } from '@vercel/queue';
import { z } from 'zod';
import { database } from '../../src/db.js';
import { deliverPush } from '../../src/apns.js';
export const POST = handleCallback(async message => {
    const { id } = z.object({ id: z.string().uuid() }).parse(message);
    await deliverPush(database(), id);
}, { retry: (_error, metadata) => metadata.deliveryCount > 5 ? { acknowledge: true } : { afterSeconds: 60 } });
export default { fetch: POST };
