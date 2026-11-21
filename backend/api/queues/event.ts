import { database } from '../../src/db.js';
import { runEventJob } from '../../src/jobs.js';
import { HTTPProviders } from '../../src/providers.js';
import { enqueue, workCallback } from '../../src/queue.js';

export const POST = workCallback(id => runEventJob(database(), new HTTPProviders(fetch, Date.now() + 45000), id, enqueue));
export default { fetch: POST };
