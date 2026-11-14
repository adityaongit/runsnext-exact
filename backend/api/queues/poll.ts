import { database } from '../../src/db.js';
import { runPollJob } from '../../src/jobs.js';
import { pollPolicy } from '../../src/monitor.js';
import { HTTPProviders } from '../../src/providers.js';
import { enqueue, workCallback } from '../../src/queue.js';

export const POST = workCallback(id => runPollJob(database(), new HTTPProviders(fetch, Date.now() + pollPolicy.deadlineMilliseconds), id, enqueue));
export default { fetch: POST };
