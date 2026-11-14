import { database } from '../src/db.js';
import { required } from '../src/environment.js';
import { safeEqual } from '../src/crypto.js';
import { dispatch } from '../src/jobs.js';
import { enqueue } from '../src/queue.js';

export default { fetch: async (request: Request) => {
    if (!safeEqual(request.headers.get('authorization') ?? '', `Bearer ${required('CRON_SECRET')}`)) return new Response('Unauthorized', { status: 401 });
    return Response.json(await dispatch(database(), enqueue));
} };
