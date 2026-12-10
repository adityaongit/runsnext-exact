import { database } from '../../src/db.js';
import { runPushJob } from '../../src/jobs.js';
import { sendPush } from '../../src/fcm.js';
import { workCallback } from '../../src/queue.js';

// sendPush picks FCM for Android registrations and APNs for the rest.
export const POST = workCallback(id => runPushJob(database(), id, sendPush));
export default { fetch: POST };
