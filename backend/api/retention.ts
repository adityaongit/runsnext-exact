import { database } from '../src/db.js';
import { required } from '../src/environment.js';
import { safeEqual } from '../src/crypto.js';
import { retainRecentHistory } from '../src/jobs.js';

export default { fetch: async (request: Request) => {
    if (!safeEqual(request.headers.get('authorization') ?? '', `Bearer ${required('CRON_SECRET')}`)) return new Response('Unauthorized', { status: 401 });
    await retainRecentHistory(database());
    return new Response(null, { status: 204 });
} };
