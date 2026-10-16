import { send } from '@vercel/queue';
import { database } from '../src/db.js';
import { required, safeEqual } from '../src/crypto.js';
import { dispatch } from '../src/monitor.js';
export default { fetch: async (request: Request) => {
    if (!safeEqual(request.headers.get('authorization') ?? '', `Bearer ${required('CRON_SECRET')}`)) return new Response('Unauthorized', { status: 401 });
    const result = await dispatch(database(), async (kind, id, key) => {
        await send(kind === 'poll' ? 'build-notifier-polls' : 'build-notifier-pushes', { id }, { idempotencyKey: key, retentionSeconds: 3600 });
    });
    return Response.json(result);
} };
