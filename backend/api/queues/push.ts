import { database } from '../../src/db.js';
import { runPushJob } from '../../src/jobs.js';
import { sendAPNs } from '../../src/apns.js';
import { workCallback } from '../../src/queue.js';

export const POST = workCallback(id => runPushJob(database(), id, sendAPNs));
export default { fetch: POST };
